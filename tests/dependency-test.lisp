(in-package #:cl-stack-cli/tests)

;;; What a plain (asdf:load-system "cl-stack-cli") brings on this Lisp.

(defun dependency-name (spec)
  "The system name SPEC, an entry of :depends-on, asks for on this Lisp, or NIL."
  (cond ((stringp spec) spec)
        ((symbolp spec) (string-downcase spec))
        ((eq (first spec) :version) (dependency-name (second spec)))
        ((eq (first spec) :feature)
         (and (uiop:featurep (second spec)) (dependency-name (third spec))))
        (t nil)))

(defun closure (system)
  "Names of the systems SYSTEM depends on, directly or not, on this Lisp."
  (let ((seen '()))
    (labels ((visit (name)
               (dolist (spec (asdf:system-depends-on (asdf:find-system name)))
                 (let ((dependency (dependency-name spec)))
                   (when (and dependency
                              (not (member dependency seen :test #'string=)))
                     (push dependency seen)
                     (visit dependency))))))
      (visit system))
    seen))

(defun in-closure-p (name)
  (and (member name (closure "cl-stack-cli") :test #'string=) t))

(deftest-parametrize a-protocol-and-a-backend-for-every-concern
    ((protocol backend)
     :ids ("process" "environment" "logging" "configuration" "arguments" "paths")
     ("process-protocol" "process-backend-uiop")
     ;; environment variables are process-protocol's, with its own per-Lisp code
     ("process-protocol" "process-protocol")
     ;; the stream backend is part of log-protocol
     ("log-protocol" "log-protocol")
     ("cl-stack-config" "toml-backend-tomlet")
     ("cli-protocol" "cli-backend-clingon")
     ;; the local filesystem is part of cl-stack-pathlib
     ("cl-stack-pathlib" "cl-stack-pathlib"))
  (ok (in-closure-p protocol))
  (ok (in-closure-p backend)))

(deftest-parametrize opt-in-systems-stay-out
    ((name)
     ("http-protocol") ("cl-stack-http") ("log4cl") ("vom") ("terminal-protocol"))
  (ng (in-closure-p name)))

(deftest nothing-depends-back-on-the-facade
  (dolist (name (closure "cl-stack-cli"))
    (when (member "cl-stack-cli" (closure name) :test #'string=)
      (fail (format nil "~a depends on cl-stack-cli" name))))
  (pass "no dependency of cl-stack-cli depends on it"))

(deftest every-backend-variable-is-set
  (ok (typep stack-process:*process-backend* 'stack-process:process-backend))
  (ok (typep stack-cli:*cli-backend* 'stack-cli:cli-backend))
  (ok (typep stack-log:*log-backend* 'stack-log:log-backend))
  (testing "BACKENDS names each"
    (let ((backends (cl-stack-cli:backends)))
      (ok (eq (getf backends :process) stack-process:*process-backend*))
      (ok (eq (getf backends :arguments) stack-cli:*cli-backend*))
      (ok (eq (getf backends :logging) stack-log:*log-backend*)))))

(deftest ensure-backends-fills-what-is-missing
  (let ((stack-process:*process-backend* nil)
        (stack-cli:*cli-backend* nil)
        (stack-log:*log-backend* nil))
    (cl-stack-cli:ensure-backends)
    (ok (typep stack-process:*process-backend* 'stack-process:process-backend))
    (ok (typep stack-cli:*cli-backend* 'stack-cli:cli-backend))
    (ok (typep stack-log:*log-backend* 'stack-log:log-backend)))
  (testing "and leaves an application's choice alone"
    (let* ((mine (stack-log:make-stream-log-backend :stream (make-broadcast-stream)))
           (stack-log:*log-backend* mine))
      (cl-stack-cli:ensure-backends)
      (ok (eq stack-log:*log-backend* mine)))))
