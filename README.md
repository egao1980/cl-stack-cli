# cl-stack-cli

One system for a command-line application on cl-stack. Depend on `cl-stack-cli` and the program has the protocols a terminal program needs, each with a backend that works on its Lisp: child processes, environment variables, logging, configuration, arguments and subcommands, paths. No backend to name, no `*…-backend*` left unset, no warning at start.

It is to command-line programs what [`cl-stack-http`](https://github.com/egao1980/cl-stack-http) is to HTTP clients and [`cl-stack-unicode`](https://github.com/egao1980/cl-stack-unicode) to Unicode. Library systems depend on protocols only; a facade like this one is where an application's backends are named.

```lisp
(defsystem "tiny"
  :depends-on ("cl-stack-cli")
  :components ((:file "tiny")))
```

```lisp
(defun greet (options arguments)
  (declare (ignore arguments))
  (let ((name (stack-cli:get-option options :name)))
    (stack-log:info "greeting" :name name)                 ; standard error, from --log-level info
    (format t "Hello, ~a!~%" name)))

(defun make-app ()
  (stack-cli:make-command
   :name "tiny" :description "A tiny program" :version "1.0.0"
   :options (list (cl-stack-cli:log-level-option :env "TINY_LOG_LEVEL"))
   :subcommands
   (list (stack-cli:make-command
          :name "greet" :description "Greet someone"
          :options (list (stack-cli:make-option :name "name" :long "name" :short #\n
                                                :kind :string :key :name :default "world"
                                                :help "Who to greet"))
          :handler #'greet))))

(defun toplevel ()
  (cl-stack-cli:main (make-app)))          ; runs, then leaves the process with the exit code
```

```text
$ tiny --log-level info greet -n Ada
Hello, Ada!
2026-12-31T16:51:23.428849Z INFO TINY - greeting name=Ada
$ tiny fail
tiny: the disk is on fire                  (exit 1)
$ tiny greet --nope
tiny: Unknown option --nope of kind LONG
Try 'tiny --help'.                         (exit 2)
```

The whole program, with a config file, a child process and its own exit code, is [`tests/tiny-app/tiny-app.lisp`](tests/tiny-app/tiny-app.lisp); the tests start it as a real process.

## What you get

| Concern | Protocol (package nickname) | Backend the facade names | Lisps |
|---|---|---|---|
| Child processes, signals, exit hooks | `process-protocol` 0.20.0 (`stack-process`) | `process-backend-uiop` 0.10.0 | every Lisp: one backend, with its own code for SBCL (Unix, Windows), Miser and ABCL inside it |
| Environment variables | `process-protocol`: `environment-variable` and its `setf`, `unset-environment-variable`, `environment` | none needed: the per-Lisp code is in the protocol | SBCL, CCL, ECL, ABCL, Miser |
| Logging | `log-protocol` 0.4.1 (`stack-log`) | log-protocol's own stream backend, on standard error | every Lisp |
| Configuration | `cl-stack-config` 0.3.2 (`stack-config`): TOML / INI file < `.env` < environment < explicit | `toml-backend-tomlet` (named by `cl-stack-config`) | every Lisp; the environment layer by itself on SBCL only ([cl-stack-config#20](https://github.com/egao1980/cl-stack-config/issues/20)) |
| Arguments, subcommands, help, completions | `cli-protocol` 0.9.0 (`stack-cli`): POSIX, PowerShell and CMD option styles | `cli-backend-clingon` 0.6.0 | every Lisp |
| Paths and filesystems | `cl-stack-pathlib` 0.30.1 (`stack-pathlib`) | its local filesystem | every Lisp |

There is no separate "environment protocol" in the stack: environment variables belong to `process-protocol` (read, set, unset and list, on every Lisp; [`cl-stack-rove`](https://github.com/egao1980/cl-stack-rove) uses the same calls), and `cl-stack-config` layers typed settings on top.

The backends are the same on every Lisp and OS, so the `.asd` has no feature expressions today. When a concern gets a better backend on some platform, the choice is made here, as `cl-stack-unicode` does.

### Not in

Add these to the application's own `:depends-on` when it needs them:

- **HTTP**: `cl-stack-http` (which names the HTTP and event backends).
- **Unicode**: `cl-stack-unicode`.
- **A third-party logger**: `log-backend-log4cl` or `log-backend-vom`, then set `stack-log:*log-backend*` before `main`; the facade leaves a backend that is already set alone.
- **Another argument parser**: `cli-backend-adopt`.
- **Terminal UI**: `tui-protocol` with `tui-backend-tty`; `terminal-protocol` is a terminal emulator, not what a plain program needs.
- **Declared commands** (`command-protocol`): commands as data for palettes and agents; `cli-protocol` is the one that reads `argv`.

## The glue

Small, and only what every program would otherwise write again. All of it uses exported symbols of the protocols.

| | |
|---|---|
| `(main command &key argv styles log-level)` | The program's entry: `run-app`, then leave the process with its exit code. |
| `(run-app command &key argv styles log-level)` | Run a `cli-protocol` command and return the exit code, without leaving the process (tests, a REPL). Sets the backends and the log level first, flushes the log after. |
| `(condition-exit-code condition)` | Generic function: the exit code for an unhandled condition. Add a method for an application's own condition type. |
| `(log-level-option &key env name)` | A `--log-level LEVEL` option for the root command, with an environment variable behind it. `run-app` applies it before the handler runs. |
| `(setup-logging &key level)`, `(parse-log-level name)`, `*default-log-level*` | The same by hand. `parse-log-level` signals `unknown-log-level` (a `cli-usage-error`) with a `use-value` restart. |
| `(ensure-backends)`, `(backends)` | Give each protocol that has no backend the default; the plist of what is in use. Called when the system loads and by `run-app`. |

Exit codes of `run-app`:

| What happened | Code | Standard error |
|---|---|---|
| the handler returned | 0 | |
| `--help`, `--version`, any `cli-exit` | the `cli-exit`'s code | its message, when the code is not 0 |
| the command line is wrong (`cli-parse-error`, `cli-usage-error`) | 2 | `name: message` and a hint to `--help` |
| Ctrl-C (`process-protocol:user-interrupt`) | 130 | `name: interrupted` |
| any other `error` | `condition-exit-code`, 1 by default | `name: message` |

To land in the debugger while developing, call `stack-cli:run` in place of `run-app`.

### Choices, for review

- **Logging goes to standard error, warnings and up.** Standard output belongs to the program's result. The level comes from `--log-level`, then the option's environment variable, then `*default-log-level*` (`:warn`).
- **log-protocol's stream backend, not log4cl or vom.** A terminal program needs lines on standard error; the built-in backend does that with no third-party system. A program that wants appenders adds a backend.
- **clingon for arguments.** It is cli-protocol's default backend (subcommands, option kinds, completions).
- **`run-app` returns, `main` exits.** The mapping of conditions to exit codes can be tested in-process.
- **No standard-stream glue.** The facade does not touch the standard streams or their encoding: there is no public call for it yet ([process-protocol#72](https://github.com/egao1980/process-protocol/issues/72)). SBCL's standard streams are UTF-8 already. On ABCL `*error-output*` is the process's standard output, so log lines and error messages go there until that issue is done; exit codes are the same.
- **No config glue.** `cl-stack-config` is used as it is. Three gaps a terminal program meets are filed there: a string path with a Windows drive letter ([#19](https://github.com/egao1980/cl-stack-config/issues/19)), the environment layer off SBCL ([#20](https://github.com/egao1980/cl-stack-config/issues/20)), a program with no config file ([#21](https://github.com/egao1980/cl-stack-config/issues/21)).
- **The entry-point glue should move to cli-protocol.** Ctrl-C, the exit code as a value, `condition-exit-code` and the `name: message` line need only cli-protocol and process-protocol ([cli-protocol#47](https://github.com/egao1980/cli-protocol/issues/47)). When they are there, this facade keeps only what crosses protocols: the log level and the backends.

## Tests

`cl-repo test`:

- the dependency closure holds a protocol and a backend for every concern, nothing opt-in, and nothing in it depends back on the facade;
- `run-app` in the image: exit codes, messages, the log level from the option and the environment;
- the tiny app as a real process in a fresh image of the same Lisp: it starts with every backend set and nothing on standard error, reads arguments, a config file and the environment, logs, runs a child process, and leaves with 0, 1, 2, 3 and 75; on Unix, Ctrl-C (SIGINT) gives 130.

CI runs them on SBCL (Linux, macOS, Windows), CCL and ABCL. On ABCL the process tests compare the one stream the program wrote to (see above), and the Ctrl-C test is skipped there and on Windows: neither can send SIGINT to a child.

## License

MIT
