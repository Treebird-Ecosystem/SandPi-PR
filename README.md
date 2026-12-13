<p align="center"><img src="assets/logo.png" alt="SandPi-PR: a sandpiper in Amazigh geometric style" width="320"></p>

# SandPi-PR

Run the [pi](https://pi.dev) coding agent on your repos in parallel, each job in a macOS sandbox, then
review the branches it made.

- **`pi-sandbox`** sets up one clone per job (only the base commit's history, no remote) and writes a
  `run.sh` for you to start. It never starts a model itself.
- **`isolated-run`** is what `run.sh` runs each job under: `sandbox-exec`, a cleared environment, a
  throwaway HOME, `/Users` unreadable, writes confined to the job's clone, outbound TCP 443 only.
- **`pi-wizard`** asks for the jobs interactively and runs `pi-sandbox` for you.

macOS only (`sandbox-exec`). Needs `bash`, `git`, `jq` and pi.

## Setup, once

Jobs never get your own pi login (`~/.pi/agent`). They log in from `~/.pi/sandbox-agent/auth.json` (or
`$PI_SANDBOX_AUTH_DIR`), which holds only keys you made for outside jobs:

```bash
mkdir -p ~/.pi/sandbox-agent && chmod 700 ~/.pi/sandbox-agent
echo '{"google": {"type": "api_key", "key": "…"}}' > ~/.pi/sandbox-agent/auth.json
chmod 600 ~/.pi/sandbox-agent/auth.json
```

Optional, for providers that rate-limit (429s), longer retries in `~/.pi/sandbox-agent/settings.json`.
Only the `retry` block reaches the sandbox:

```json
{"retry": {"maxRetries": 6, "baseDelayMs": 5000, "maxAgentDelayMs": 120000}}
```

## Use

```bash
./pi-sandbox -m google/gemini-4-neon \
  --job snow --repo ~/code/game --prompt "Add a snow field. Only change the field code." \
  --job ice  --repo ~/code/game --prompt-file ice.md
# prints /private/tmp/pi-sandbox/<time>/launcher/run.sh. Start it yourself, then:
cat /private/tmp/pi-sandbox/<time>/launcher/back.txt   # how to fetch each branch back
```

`./pi-sandbox --help` lists the flags. Some you may need:

- `-i`: one job, interactive: `run.sh` opens pi's terminal UI in your terminal, so you watch and steer it live.
  Without `-i`, jobs run in the background and `launcher/watch.sh <job>` follows a job's log live.

- `-m provider/id`: any pi model id, including Workers AI ids with `@` (`workersai/@cf/…`).
- `-p <port>`: lets jobs reach `localhost:<port>`, for a model served on this machine (LM Studio 1234,
  Ollama 11434) or a local key relay. Anything else listening on that port is reachable too.
- `--base REF`, `--branch NAME`: per job; defaults are `origin/main` and `pi/<job>`.

The work root defaults to `/private/tmp`, which a reboot clears, so fetch the branches back first.

## What the sandbox does not stop

pi's tools run inside the same sandbox as pi, so **a job can read the key it was given**, and with a shell
and HTTPS it can send that key anywhere. Use a key made for outside jobs that you can restrict and rotate,
never your main one. The sandbox keeps the rest of your home directory, other keys and other jobs out of
the job's reach. It does not protect the job's own key.

## Tests

```bash
bash test/pi-sandbox.test.sh   # the sandbox checks run on macOS, the rest on Linux too
```

## License

MIT
