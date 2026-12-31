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

(defun app-part (error-output)
  "What the app wrote to standard error: the lines after the marker."
  (let ((at (search *marker* error-output)))
    (and at
         (string-left-trim '(#\Return #\Newline)
                           (subseq error-output (+ at (length *marker*)))))))

(defun lines (string)
  (remove "" (mapcar (lambda (line) (string-right-trim '(#\Return) line))
                     (uiop:split-string string :separator '(#\Newline)))
          :test #'string=))

(defun run-tiny-process (command argv &rest environment)
  "→ (values exit-code standard-output-lines app-error-lines whole-error-output)."
  (multiple-value-bind (code out err)
      (stack-process:run command
                         :env (cons (format nil "TINY_ARGV=~{~a~^|~}" argv) environment)
                         :output :string :error-output :string
                         :timeout 1500)
    (values code (lines out) (lines (or (app-part err) "")) err)))

(deftest the-app-starts-with-every-backend-and-no-warning
  (call-with-tiny-command
   (lambda (command)
     (multiple-value-bind (code out app-err err) (run-tiny-process command '("backends"))
       (ok (eql code 0))
       (ok (app-part err) "the image loaded")
       (ok (= (length out) 3))
       (dolist (line out)
         (ng (search "nil" line :test #'char-equal) line))
       (ok (null app-err) "nothing on standard error")
       (ng (search "unavailable" err :test #'char-equal))
       (ng (search "backend* is nil" err :test #'char-equal))))))

(deftest the-app-does-its-work
  (call-with-tiny-command
   (lambda (command)
     (testing "arguments, a config file and the environment, a log line"
       (multiple-value-bind (code out app-err)
           (run-tiny-process command
                             (list "--log-level" "info" "greet" "--name" "Ada"
                                   "--config" (tiny-toml))
                             "TINY_GREETING=Hey")
         (ok (eql code 0))
         (ok (equal out '("Hey, Ada!")))
         (ok (= (length app-err) 1))
         (ok (search "greeting name=Ada" (first app-err)))))
     (testing "a child process"
       (multiple-value-bind (code out app-err) (run-tiny-process command '("child"))
         (ok (eql code 0))
         (ok (equal out '("child said: from a child (exit 0)")))
         (ok (null app-err)))))))

(deftest the-process-exit-code
  (call-with-tiny-command
   (lambda (command)
     (testing "an error: 1 and one line"
       (multiple-value-bind (code out app-err) (run-tiny-process command '("fail"))
         (ok (eql code 1))
         (ok (null out))
         (ok (equal app-err '("tiny: the disk is on fire")))))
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
                  (ok (string= (read-line (stack-process:stdout process)) "waiting"))
                  (stack-process:kill process :signal :int)
                  (ok (eql (stack-process:wait process :timeout 120) 130)))
             (when (stack-process:alive-p process)
               (stack-process:kill process :force t))))))))
