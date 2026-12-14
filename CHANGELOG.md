# Changelog

## 2026-12-13

### Added
- `pi-sandbox -i`: one job in pi's terminal UI, in your terminal, so you can watch and steer it.
  `isolated-run --foreground` runs the command in the terminal's process group (pi's UI could not take the
  terminal from a background group); `TERM` and `COLORTERM` now reach the sandbox.
- Background jobs log pi's JSON event stream (`pi --mode json`) as they work, and each launcher gets a
  `watch.sh <job>` that shows it as readable text.
- Committed work survives an `rm -rf` of the clone: the sandbox refuses deleting or renaming the work
  folder and deleting or rewriting anything in its `.git/objects` (git's `tmp_*` and `*.lock` aside).
  `pi-sandbox` sets `gc.auto 0` and `maintenance.auto false` on each clone. README: how to recover.
- README: watching jobs, running a local model (llama.cpp, vision), recovering deleted work.

### Fixed
- `test/pi-sandbox.test.sh` made its temp dir in `/tmp`, which the sandbox refuses; with `mktemp` failing,
  `T` was empty, `cd ""` stayed in the current folder, and the EXIT trap deleted it. A job running the
  tests inside the sandbox lost its whole clone. The temp dir is now under `$TMPDIR`, and the test stops
  if it can't make one.

## 2026-12-13, first release

- `pi-sandbox`: one clone per job (base commit's history only, no remote), a `run.sh` the owner starts,
  `back.txt` to fetch branches back.
- `isolated-run`: `sandbox-exec`, cleared environment, throwaway HOME, `/Users` unreadable, writes
  confined, outbound TCP 443 only; one provider's login per job; `models.json` copied when it holds no
  secret-looking value; only the `retry` block of `settings.json`.
- `-p <port>` (`--allow-local-port`): reach one loopback port, for a local model or key relay.
- `-m` accepts `@` (Workers AI ids).
- `pi-wizard`: interactive front end.
