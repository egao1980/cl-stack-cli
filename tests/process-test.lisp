(in-package #:cl-stack-cli/tests)

;;; The tiny app as a real process: a fresh image of this Lisp that loads
;;; cl-stack-cli/tiny-app and calls its TOPLEVEL.

(defparameter *marker* ";; tiny starts"
  "Written to standard error once the image is loaded: what follows is the app's.")

(defun source-directories ()
  "The directories of every system loaded here, for the child's ASDF."
  (let ((directories '()))
    (dolist (name (asdf:already-loaded-systems) directories)
      (let ((directory (ignore-errors
                        (asdf:system-source-directory (asdf:find-system name nil)))))
        (when directory
          (pushnew (namestring directory) directories :test #'string=))))))

(defun write-loader (stream)
  (let ((*print-readably* nil) (*package* (find-package :cl-user)))
    (format stream "(require \"asdf\")~%")
    (format stream "(dolist (d '~s) (push (pathname d) asdf:*central-registry*))~%"
            (source-directories))
    (format stream "(let ((*standard-output* (make-broadcast-stream)))~%  (asdf:load-system \"cl-stack-cli/tiny-app\"))~%")
    (format stream "(format *error-output* \"~~&~a~~%\")~%(finish-output *error-output*)~%"
            *marker*)
    (format stream "(uiop:symbol-call \"CL-STACK-CLI/TINY-APP\" \"TOPLEVEL\"~%  (remove \"\" (uiop:split-string (or (uiop:getenv \"TINY_ARGV\") \"\") :separator \"|\") :test #'string=))~%")))

(defun call-with-tiny-command (function)
  "Call FUNCTION with the argv that starts the tiny app in a fresh image, or
skip when this Lisp has no known launcher."
  (let ((image (stack-process:fresh-image-command)))
    (if (null image)
        (skip "no launcher for a fresh image of this Lisp")
        (uiop:with-temporary-file (:stream stream :pathname loader :type "lisp"
                                   :prefix "tiny-loader")
          (write-loader stream)
          (finish-output stream)
          (close stream)
          (funcall function (append image (list "--load" (uiop:native-namestring loader))))))))

(defun app-part (output)
  "What the app wrote to OUTPUT: the text after the marker, or NIL without one."
  (let ((at (search *marker* output)))
    (and at
         (string-left-trim '(#\Return #\Newline)
                           (subseq output (+ at (length *marker*)))))))

(defun lines (string)
  (remove "" (mapcar (lambda (line) (string-right-trim '(#\Return) line))
                     (uiop:split-string string :separator '(#\Newline)))
          :test #'string=))

(defun run-tiny-process (command argv &rest environment)
  "Run the tiny app on ARGV as a process.
→ (values exit-code output-lines error-lines merged-p whole-error-output).

The app writes the marker to *ERROR-OUTPUT* when it starts. On most Lisps
that is the process's standard error: OUTPUT-LINES is all of standard output
and ERROR-LINES what followed the marker. A Lisp whose *ERROR-OUTPUT* is the
process's standard output (ABCL, process-protocol#72) gives the marker there:
MERGED-P is true, OUTPUT-LINES is everything after the marker (the image's
banner is before it) and ERROR-LINES is NIL."
  (multiple-value-bind (code out err)
      (stack-process:run command
                         :env (cons (format nil "TINY_ARGV=~{~a~^|~}" argv) environment)
                         :output :string :error-output :string
                         :timeout 1500)
    (let ((merged (and (app-part out) t)))
      (values code
              (lines (if merged (app-part out) out))
              (lines (or (app-part err) ""))
              merged
              err))))

(defun output-is (out err merged expected-out expected-err)
  "True when the app wrote the lines EXPECTED-OUT to standard output and one
line holding each string of EXPECTED-ERR to standard error; for a MERGED-P run,
when the one stream holds exactly those lines."
  (flet ((all-found (fragments lines)
           (every (lambda (fragment) (find fragment lines :test #'search)) fragments)))
    (if merged
        (and (= (length out) (+ (length expected-out) (length expected-err)))
             (all-found (append expected-out expected-err) out))
        (and (equal out expected-out)
             (= (length err) (length expected-err))
             (all-found expected-err err)))))

(deftest the-app-starts-with-every-backend-and-no-warning
  (call-with-tiny-command
   (lambda (command)
     (multiple-value-bind (code out app-err merged err)
         (run-tiny-process command '("backends"))
       (ok (eql code 0))
       (ok (or merged (app-part err)) "the image loaded")
       (ok (output-is out app-err merged
                      '("process: uiop-process-backend"
                        "arguments: clingon-backend"
                        "logging: stream-log-backend")
                      '())
           "a backend for each, and nothing else written")
       (ng (search "unavailable" err :test #'char-equal))
       (ng (search "backend* is nil" err :test #'char-equal))
       (if merged
           (skip "this Lisp's *ERROR-OUTPUT* is the process's standard output (process-protocol#72)")
           (pass "standard error is its own stream"))))))

(deftest the-app-does-its-work
  (call-with-tiny-command
   (lambda (command)
     (testing "arguments, a config file and the environment, a log line"
       (multiple-value-bind (code out app-err merged)
           (run-tiny-process command
                             (list "--log-level" "info" "greet" "--name" "Ada"
                                   "--config" (tiny-toml))
                             "TINY_GREETING=Hey")
         (ok (eql code 0))
         (ok (output-is out app-err merged '("Hey, Ada!") '("greeting name=Ada")))))
     (testing "a child process"
       (multiple-value-bind (code out app-err merged) (run-tiny-process command '("child"))
         (ok (eql code 0))
         (ok (output-is out app-err merged '("child said: from a child (exit 0)") '())))))))

(deftest the-process-exit-code
  (call-with-tiny-command
   (lambda (command)
     (testing "an error: 1 and one line"
       (multiple-value-bind (code out app-err merged) (run-tiny-process command '("fail"))
         (ok (eql code 1))
         (ok (output-is out app-err merged '() '("tiny: the disk is on fire")))))
     (testing "an application condition: its own code"
       (ok (eql (run-tiny-process command '("fail" "--busy")) 75)))
     (testing "a usage error: 2"
       (ok (eql (run-tiny-process command '("greet" "--nope")) 2)))
     (testing "a requested exit: its code"
       (ok (eql (run-tiny-process command '("leave")) 3))))))

(deftest ctrl-c-is-130
  (if (or (stack-process:windows-p)
          (not (stack-process:user-interrupt-supported-p)))
      (skip "no SIGINT to send to a child here")
      (call-with-tiny-command
       (lambda (command)
         (let ((process (stack-process:launch command
                                              :env '("TINY_ARGV=wait")
                                              :output :stream :error-output nil
                                              :element-type 'character)))
           (unwind-protect
                (progn
                  ;; an image may print a banner first
                  (ok (loop repeat 100
                            for line = (read-line (stack-process:stdout process) nil)
                            while line
                              thereis (string= (string-right-trim '(#\Return) line)
                                               "waiting"))
                      "the app is waiting")
                  ;; a Lisp that cannot send SIGINT (the JVM sends only TERM and KILL)
                  (if (handler-case (progn (stack-process:kill process :signal :int) t)
                        (stack-process:process-not-supported () nil))
                      (ok (eql (stack-process:wait process :timeout 120) 130))
                      (skip "this Lisp cannot send SIGINT to a child")))
             (when (stack-process:alive-p process)
               (stack-process:kill process :force t))))))))
