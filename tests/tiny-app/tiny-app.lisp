(defpackage #:cl-stack-cli/tiny-app
  (:use #:cl)
  (:export #:make-app
           #:toplevel
           #:busy))
(in-package #:cl-stack-cli/tiny-app)

;;; A whole command-line program on the facade. Its only dependency is
;;; cl-stack-cli; every package below comes with it: stack-cli (arguments),
;;; stack-log, stack-config, stack-process, and cl-stack-cli itself for the
;;; entry point. The tests start it as a real process.

(defun environment-alist ()
  "This process's environment as ((NAME . VALUE) ...), for cl-stack-config."
  ;; cl-stack-config reads the environment by itself on SBCL only
  ;; (cl-stack-config#20); process-protocol has it on every Lisp.
  (mapcar (lambda (entry)
            (let ((split (position #\= entry :start 1)))
              (cons (subseq entry 0 split)
                    (if split (subseq entry (1+ split)) ""))))
          (stack-process:environment)))

(defun greeting (config-file)
  "The greeting: `greeting' in CONFIG-FILE, or TINY_GREETING over it."
  (if config-file
      (stack-config:get-string
       ;; A pathname, not the string from the command line: cl-stack-config
       ;; misreads a string with a Windows drive letter (cl-stack-config#19).
       (stack-config:load (uiop:parse-native-namestring config-file)
                          :prefix "TINY" :environ (environment-alist))
       "greeting" :default "Hello")
      "Hello"))

(defun greet (options arguments)
  (declare (ignore arguments))
  (let ((name (stack-cli:get-option options :name)))
    (stack-log:info "greeting" :name name)
    (format t "~a, ~a!~%" (greeting (stack-cli:get-option options :config)) name)))

(defun child (options arguments)
  (declare (ignore options arguments))
  (multiple-value-bind (code output)
      (stack-process:run (if (stack-process:windows-p)
                             '("cmd" "/c" "echo" "from a child")
                             '("echo" "from a child"))
                         :output :string)
    (format t "child said: ~a (exit ~d)~%"
            (string-trim '(#\Space #\Return #\Newline) output) code)))

(defun backends (options arguments)
  (declare (ignore options arguments))
  (loop for (concern backend) on (cl-stack-cli:backends) by #'cddr
        do (format t "~(~a~): ~:[NIL~;~:*~(~a~)~]~%"
                   concern (and backend (type-of backend)))))

(define-condition busy (error) ()
  (:report "the resource is busy, try again later"))

;; An application's own condition gets its own exit code (75: EX_TEMPFAIL).
(defmethod cl-stack-cli:condition-exit-code ((condition busy))
  75)

(defun fail (options arguments)
  (declare (ignore arguments))
  (if (stack-cli:get-option options :busy)
      (error 'busy)
      (error "the disk is on fire")))

(defun leave (options arguments)
  (declare (ignore options arguments))
  (error 'stack-cli:cli-exit :code 3 :message "leaving with 3"))

(defun wait (options arguments)
  (declare (ignore options arguments))
  (format t "waiting~%")
  (finish-output)
  (sleep 120))

(defun make-app ()
  (stack-cli:make-command
   :name "tiny"
   :description "A tiny program on cl-stack-cli"
   :version "1.0.0"
   :options (list (cl-stack-cli:log-level-option :env "TINY_LOG_LEVEL"))
   :subcommands
   (list (stack-cli:make-command
          :name "greet" :description "Greet someone"
          :options (list (stack-cli:make-option :name "name" :long "name" :short #\n
                                                :kind :string :key :name
                                                :default "world"
                                                :help "Who to greet")
                         (stack-cli:make-option :name "config" :long "config"
                                                :kind :string :key :config
                                                :help "A TOML file with `greeting'"))
          :handler #'greet)
         (stack-cli:make-command :name "child" :description "Run a child process"
                                 :handler #'child)
         (stack-cli:make-command :name "backends" :description "Show the backends"
                                 :handler #'backends)
         (stack-cli:make-command
          :name "fail" :description "Fail"
          :options (list (stack-cli:make-option :name "busy" :long "busy" :kind :flag
                                                :key :busy :help "Fail as busy"))
          :handler #'fail)
         (stack-cli:make-command :name "leave" :description "Exit with code 3"
                                 :handler #'leave)
         (stack-cli:make-command :name "wait" :description "Wait for Ctrl-C"
                                 :handler #'wait))))

(defun toplevel (&optional (argv (uiop:command-line-arguments)))
  "The program's entry: run and leave the process with the exit code."
  (cl-stack-cli:main (make-app) :argv argv))
