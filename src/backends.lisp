(in-package #:cl-stack-cli)

;;; The backends this facade names. process-backend-uiop and
;;; cli-backend-clingon set their protocol's variable when they load;
;;; log-protocol makes its stream backend at the first record. ENSURE-BACKENDS
;;; makes all three true at a known point, and again after a caller cleared one.

(defun backends ()
  "The backend in use for each concern that has a backend variable, as a plist:
:PROCESS (process-protocol), :ARGUMENTS (cli-protocol), :LOGGING (log-protocol)."
  (list :process process-protocol:*process-backend*
        :arguments cli-protocol:*cli-backend*
        :logging log-protocol:*log-backend*))

(defun ensure-backends ()
  "Give each protocol of BACKENDS that has no backend the facade's default:
UIOP for processes, clingon for arguments, log-protocol's stream backend on
*ERROR-OUTPUT* for logging. A backend already set is left alone. → BACKENDS."
  (unless process-protocol:*process-backend*
    (process-backend-uiop:use-uiop-process-backend))
  (unless cli-protocol:*cli-backend*
    (cli-backend-clingon:use-clingon-backend))
  (unless log-protocol:*log-backend*
    ;; No :STREAM: the backend writes to *ERROR-OUTPUT* as it is at each record.
    (setf log-protocol:*log-backend* (log-protocol:make-stream-log-backend)))
  (backends))

(ensure-backends)
