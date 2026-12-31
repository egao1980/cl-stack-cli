(in-package #:cl-stack-cli)

;;; The entry point of a terminal program: run a cli-protocol command and turn
;;; what happens into an exit code and, for a failure, one line on standard
;;; error.

(defconstant +interrupted+ 130
  "The exit code after Ctrl-C: 128 + SIGINT, as shells report it.")

(defgeneric condition-exit-code (condition)
  (:documentation "The exit code of a program that ends with CONDITION unhandled.
An application adds methods for its own condition types.")
  (:method ((condition error)) 1)
  (:method ((condition cli-protocol:cli-parse-error)) 2)
  (:method ((condition cli-protocol:cli-usage-error)) 2)
  (:method ((condition cli-protocol:cli-exit)) (cli-protocol:cli-exit-code condition)))

(defun %report (command format-control &rest arguments)
  "One line on *ERROR-OUTPUT*, led by COMMAND's name."
  (format *error-output* "~&~a: ~?~%"
          (cli-protocol:cli-command-name command) format-control arguments)
  (finish-output *error-output*))

(defun %requested-log-level (command argv styles)
  "The value of COMMAND's :LOG-LEVEL option in ARGV (LOG-LEVEL-OPTION: the
option, else its environment variable), or NIL. A command line that does not
parse gives NIL here; RUN reports it."
  (handler-case
      (cli-protocol:get-option (cli-protocol:parse command argv :styles styles)
                               :log-level)
    ((or cli-protocol:cli-error cli-protocol:cli-exit) () nil)))

(defun run-app (command &key (argv (uiop:command-line-arguments))
                          (styles cli-protocol:*cli-option-styles*)
                          log-level)
  "Run COMMAND, a cli-protocol command, on ARGV and return the exit code. It
does not leave the process: MAIN does.

Before the handler runs: every backend is set (ENSURE-BACKENDS) and the log
level is LOG-LEVEL, else the command's LOG-LEVEL-OPTION, else
*DEFAULT-LOG-LEVEL*.

The exit code: 0 when the handler returns; a CLI-EXIT's own code (--help and
--version are 0); 130 after Ctrl-C (process-protocol's USER-INTERRUPT); for
any other ERROR, CONDITION-EXIT-CODE: 2 for a command line that is wrong, 1
otherwise. A failure writes one line, `name: message', to *ERROR-OUTPUT*. To
get the debugger, call cli-protocol's RUN."
  (handler-case
      (progn
        (setup-logging :level (or log-level
                                  (%requested-log-level command argv styles)))
        (unwind-protect
             (cli-protocol:run command :argv argv :styles styles)
          (log-protocol:flush))
        0)
    (cli-protocol:cli-exit (condition)
      (let ((code (condition-exit-code condition))
            (message (cli-protocol:cli-error-message condition)))
        (when (and message (/= code 0))
          (%report command "~a" message))
        code))
    (process-protocol:user-interrupt ()
      (%report command "interrupted")
      +interrupted+)
    ((or cli-protocol:cli-parse-error cli-protocol:cli-usage-error) (condition)
      (%report command "~a~%Try '~a --help'." condition
               (cli-protocol:cli-command-name command))
      (condition-exit-code condition))
    (error (condition)
      (%report command "~a" condition)
      (condition-exit-code condition))))

(defun main (command &rest keys &key argv styles log-level)
  "The entry point of a program: RUN-APP on COMMAND with KEYS, then leave the
process with its exit code. Standard output and error are flushed first."
  (declare (ignore argv styles log-level))
  (uiop:quit (apply #'run-app command keys)))
