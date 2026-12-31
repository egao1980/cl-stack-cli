(in-package #:cl-stack-cli)

;;; Logging for a terminal program: records go to standard error, the level
;;; comes from an option or an environment variable.

(defparameter *log-levels* '(:trace :debug :info :warn :error :fatal)
  "log-protocol's levels, lowest first.")

(defvar *default-log-level* :warn
  "The level SETUP-LOGGING and RUN-APP use when none is asked for. A terminal
program's standard error is for the person at the terminal: warnings and up.")

(define-condition unknown-log-level (cli-protocol:cli-usage-error)
  ((name :initarg :name :reader unknown-log-level-name))
  (:report (lambda (condition stream)
             (format stream "~s is not a log level (~{~(~a~)~^, ~})"
                     (unknown-log-level-name condition) *log-levels*)))
  (:documentation "PARSE-LOG-LEVEL was given a name that is no level. USE-VALUE
supplies a level."))

(defun parse-log-level (name)
  "The log-protocol level NAME (a string or symbol, any case) names:
:TRACE :DEBUG :INFO :WARN :ERROR :FATAL. Anything else signals
UNKNOWN-LOG-LEVEL, with a USE-VALUE restart that takes a level."
  (let ((level (and (or (stringp name) (symbolp name))
                    (find (string name) *log-levels* :test #'string-equal))))
    (or level
        (restart-case (error 'unknown-log-level :name name)
          (use-value (value)
            :report "Use another log level."
            :interactive (lambda ()
                           (format *query-io* "Log level: ")
                           (force-output *query-io*)
                           (list (read-line *query-io*)))
            (parse-log-level value))))))

(defun log-level-option (&key (env "LOG_LEVEL") (name "log-level"))
  "A cli-protocol option --log-level LEVEL for an application's root command.
Its value is one of the level names; without the option the environment
variable ENV (a name, a list of names, or NIL for none) gives it. RUN-APP
reads the option under the key :LOG-LEVEL and sets the level before the
handler runs."
  (cli-protocol:make-option
   :name name :long name :kind :choice :key :log-level
   :choices (mapcar #'string-downcase *log-levels*)
   :env env
   :help (format nil "Log to standard error from this level up (default ~(~a~))"
                 *default-log-level*)))

(defun setup-logging (&key level)
  "Make sure logging has a backend (ENSURE-BACKENDS: standard error unless the
application chose one) and set log-protocol's level to LEVEL, a name as
PARSE-LOG-LEVEL takes, or *DEFAULT-LOG-LEVEL* when LEVEL is NIL. → the level."
  (ensure-backends)
  (log-protocol:set-level (parse-log-level (or level *default-log-level*))))
