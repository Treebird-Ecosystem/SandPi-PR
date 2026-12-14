# Changelog

## 2026-12-14

### Security
- **A `-i` job could make the cleanup kill any of your processes** (introduced earlier the same day, in
  `c965c67`). The cleanup read the job's process-group id from a file in the job's own HOME, which the job can
  write: a job that wrote another group's id got it killed, and `-1` would have meant every process of yours.
  The record now lives in a control folder the sandbox refuses the job to read or write, and only a plain id
  above 1 is used. Found by a third independent review; a test now has a job aim the cleanup at a victim, which
  must survive (under `c965c67` it was killed). A pid recorded at exit is no longer killed once reaped.
- **A job could type commands into your terminal.** A sandboxed job shared the terminal it was started from,
  so it could push keystrokes into it (the TIOCSTI ioctl, via `/dev/tty`, its inherited stdin/stdout, or the
  terminal opened by path) for your shell to run after the job ended, and could read or write your other
  terminal windows. Both modes were affected; `-i` most directly. Now:
  - background jobs run in a session of their own (`setsid`) with no controlling terminal, and a terminal
    on stdin is not passed in;
  - every terminal device (`/dev/tty`, `/dev/ttysN`) is refused in the sandbox;
  - `-i` gives the job a fresh pty of its own (`script`), and only that one: pi's UI still works;
  - anything a `-i` job leaves attached to that pty (a `nohup` dev server) is killed when it ends.
  - a terminal on stdout or stderr (`isolated-run` run by hand) is copied through a pipe on the host side,
    so the job never holds it (it could read what you type or switch off echo);
  - when a `-i` job ends, its process group is killed (a `nohup` dev server stays in it), then anything
    still on its pty. A job that calls `setsid` itself can outlive the job in either mode (still sandboxed).
  Test: a probe tries every route; under the old `isolated-run` your shell read `echo PWNED` afterwards.
  A second independent review found the stdout/stderr and leftover gaps; both are covered by the probe now.
- **Committed work could still be destroyed** by renaming `.git` (or the clone's folder) away and deleting
  it. Now no directory above `.git/objects` can be renamed or deleted from inside the job. The test runs
  each attack separately (truncate a writable object, rename `.git`, `rm -rf`) and fails without the rule.

### Changed
- `watch.sh` shows errors and retries (a 429, for example) and stops by itself at `pi exit`.
- git's `.tmp-*`, `*.keep` and `info/packs_*` files may be deleted inside the job (fetch and repack left them behind).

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
