;;; One system a command-line application depends on: the protocols a terminal
;;; program needs, each with a backend that works on this Lisp (cl-stack#1469).
;;; Library systems depend on protocols only; this facade is the place that
;;; names backends. HTTP is not here: an application that needs it adds
;;; cl-stack-http.
(defsystem "cl-stack-cli"
  :version "0.1.0"
  :description "Facade for command-line apps on cl-stack: the protocols a terminal program needs, each with a working backend (process, environment, logging, config, arguments, paths)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on (;; Child processes, signals, exit hooks, Ctrl-C and this process's
               ;; environment variables (ENVIRONMENT-VARIABLE and its SETF, on
               ;; every Lisp; the per-Lisp code is in the protocol).
               (:version "process-protocol" "0.20.0")
               (:version "process-backend-uiop" "0.10.0")
               ;; Logging. The backend is log-protocol's own stream backend, on
               ;; standard error: no third-party logger in a terminal program.
               (:version "log-protocol" "0.4.1")
               ;; Configuration: TOML / INI file < .env < environment < explicit.
               ;; It names its TOML backend (toml-backend-tomlet) itself.
               (:version "cl-stack-config" "0.3.2")
               ;; Arguments, subcommands, help, completions.
               (:version "cli-protocol" "0.9.0")
               (:version "cli-backend-clingon" "0.6.0")
               ;; Paths and filesystems.
               (:version "cl-stack-pathlib" "0.30.1"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "backends")
               (:file "logging")
               (:file "main"))
  :in-order-to ((test-op (test-op "cl-stack-cli/tests"))))

;;; The application the tests start as a real process, and the README's example.
(defsystem "cl-stack-cli/tiny-app"
  :depends-on ("cl-stack-cli")
  :pathname "tests/tiny-app"
  :components ((:file "tiny-app")))

(defsystem "cl-stack-cli/tests"
  :depends-on ("cl-stack-cli"
               "cl-stack-cli/tiny-app"
               (:version "rove" "0.16.0"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "dependency-test")
               (:file "main-test")
               (:file "process-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))
