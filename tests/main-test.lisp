(in-package #:cl-stack-cli/tests)

;;; RUN-APP in this image: exit codes, messages, the log level.

(defun run-tiny (&rest argv)
  "Run the tiny app on ARGV. → (values exit-code standard-output error-output)."
  (let* ((out (make-string-output-stream))
         (err (make-string-output-stream))
         (stack-log:*log-level* stack-log:*log-level*)
         (code (let ((*standard-output* out)
                     (*error-output* err))
                 (cl-stack-cli:run-app (cl-stack-cli/tiny-app:make-app) :argv argv))))
    (values code (get-output-stream-string out) (get-output-stream-string err))))

(defun call-with-environment-variable (name value thunk)
  (let ((before (stack-process:environment-variable name)))
    (setf (stack-process:environment-variable name) value)
    (unwind-protect (funcall thunk)
      (if before
          (setf (stack-process:environment-variable name) before)
          (stack-process:unset-environment-variable name)))))

(defun tiny-toml ()
  (uiop:native-namestring
   (asdf:system-relative-pathname "cl-stack-cli" "tests/tiny-app/tiny.toml")))

(deftest success-is-zero
  (multiple-value-bind (code out err) (run-tiny "greet" "--name" "Ada")
    (ok (eql code 0))
    (ok (string= out (format nil "Hello, Ada!~%")))
    (ok (string= err ""))))

(deftest a-usage-error-is-two
  (multiple-value-bind (code out err) (run-tiny "greet" "--nope")
    (ok (eql code 2))
    (ok (string= out ""))
    (ok (search "tiny: Unknown option --nope" err))
    (ok (search "tiny --help" err)))
  (testing "no subcommand"
    (ok (eql (run-tiny) 2))))

(deftest an-error-is-one-with-its-message
  (multiple-value-bind (code out err) (run-tiny "fail")
    (ok (eql code 1))
    (ok (string= out ""))
    (ok (string= err (format nil "tiny: the disk is on fire~%")))))

(deftest an-application-condition-has-its-own-code
  (multiple-value-bind (code out err) (run-tiny "fail" "--busy")
    (declare (ignore out))
    (ok (eql code 75))
    (ok (string= err (format nil "tiny: the resource is busy, try again later~%")))))

(deftest a-requested-exit-keeps-its-code
  (multiple-value-bind (code out err) (run-tiny "leave")
    (declare (ignore out))
    (ok (eql code 3))
    (ok (string= err (format nil "tiny: leaving with 3~%"))))
  (testing "--help is a clean exit"
    (multiple-value-bind (code out err) (run-tiny "--help")
      (ok (eql code 0))
      (ok (search "greet" out))
      (ok (string= err "")))))

(deftest the-log-level
  (testing "warnings and up by default: an info line is not written"
    (ok (string= (nth-value 2 (run-tiny "greet")) "")))
  (testing "--log-level"
    (let ((err (nth-value 2 (run-tiny "--log-level" "info" "greet" "-n" "Ada"))))
      (ok (search "greeting" err))
      (ok (search "name=Ada" err))))
  (testing "the environment variable the option names"
    (call-with-environment-variable
     "TINY_LOG_LEVEL" "info"
     (lambda ()
       (ok (search "greeting" (nth-value 2 (run-tiny "greet"))))
       (testing "the option wins"
         (ok (string= (nth-value 2 (run-tiny "--log-level" "error" "greet")) ""))))))
  (testing "a level that does not exist is a usage error"
    (multiple-value-bind (code out err) (run-tiny "--log-level" "loud" "greet")
      (declare (ignore out))
      (ok (eql code 2))
      (ok (search "loud" err))))
  (testing "SETUP-LOGGING sets log-protocol's level"
    (let ((stack-log:*log-level* :fatal))
      (ok (eq (cl-stack-cli:setup-logging :level "debug") :debug))
      (ok (eq stack-log:*log-level* :debug))
      (testing "and the default without one"
        (cl-stack-cli:setup-logging)
        (ok (eq stack-log:*log-level* cl-stack-cli:*default-log-level*))))))

(deftest parse-log-level
  (ok (eq (cl-stack-cli:parse-log-level "debug") :debug))
  (ok (eq (cl-stack-cli:parse-log-level "WARN") :warn))
  (ok (eq (cl-stack-cli:parse-log-level :error) :error))
  (ok (signals (cl-stack-cli:parse-log-level "loud") 'cl-stack-cli:unknown-log-level))
  (ok (typep (make-condition 'cl-stack-cli:unknown-log-level :name "loud")
             'stack-cli:cli-usage-error))
  (testing "USE-VALUE supplies a level"
    (let ((level (handler-bind ((cl-stack-cli:unknown-log-level
                                  (lambda (condition)
                                    (use-value :info condition))))
                   (cl-stack-cli:parse-log-level "loud"))))
      (ok (eq level :info)))))

(deftest configuration-from-a-file-and-the-environment
  (ok (string= (nth-value 1 (run-tiny "greet" "--config" (tiny-toml)))
               (format nil "Hi, world!~%")))
  (call-with-environment-variable
   "TINY_GREETING" "Hey"
   (lambda ()
     (ok (string= (nth-value 1 (run-tiny "greet" "--config" (tiny-toml)))
                  (format nil "Hey, world!~%"))))))

(deftest a-child-process
  (multiple-value-bind (code out) (run-tiny "child")
    (ok (eql code 0))
    (ok (string= out (format nil "child said: from a child (exit 0)~%")))))
