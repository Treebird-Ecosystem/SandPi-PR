<p align="center"><img src="assets/logo.png" alt="SandPi-PR: a sandpiper in Amazigh geometric style" width="320"></p>

# SandPi-PR

Run the [pi](https://pi.dev) coding agent on your repos in parallel, each job in a macOS sandbox, then
review the branches it made.

- **`pi-sandbox`** sets up one clone per job (only the base commit's history, no remote) and writes a
  `run.sh` for you to start. It never starts a model itself.
- **`isolated-run`** is what `run.sh` runs each job under: `sandbox-exec`, a cleared environment, a
  throwaway HOME, `/Users` unreadable, writes confined to the job's clone, outbound TCP 443 only, and no
  access to your terminal (a job can't type into it; `-i` gets a fresh terminal of its own).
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

- `-i`: one job, interactive. `run.sh` opens pi's terminal UI in your terminal (the job runs in the
  terminal's foreground, still sandboxed), so you watch it and steer it live; quit pi to end the job.
- `-m provider/id`: any pi model id, including Workers AI ids with `@` (`workersai/@cf/…`).
- `-p <port>`: lets jobs reach `localhost:<port>`, for a model served on this machine (LM Studio 1234,
  Ollama 11434, llama.cpp) or a local key relay. Anything else listening on that port is reachable too.
- `--base REF`, `--branch NAME`: per job; defaults are `origin/main` and `pi/<job>`. A later step can
  start from an earlier job's branch once you've fetched it back (`--base pi/<job>`).

## Watching jobs

Background jobs write pi's JSON event stream to `launcher/<job>.log` as they work, and the log ends with
`pi exit N`. Follow one as readable text, the model's words and each tool call:

```bash
/private/tmp/pi-sandbox/<time>/launcher/watch.sh <job>
```

## A local model

Serve it on loopback, add it to the outside-job login, and pass its port with `-p`. For example, llama.cpp
on port 8103:

```bash
llama-server -m model.gguf --host 127.0.0.1 --port 8103 --jinja -c 65536
jq '.providers.llamacpp = {baseUrl: "http://localhost:8103/v1", api: "openai-completions",
    models: [{id: "local", input: ["text"], contextWindow: 65536, maxTokens: 16384}]}' \
  ~/.pi/sandbox-agent/models.json > m.json && mv m.json ~/.pi/sandbox-agent/models.json   # or create it
# pi-sandbox wants a login entry for the provider; a placeholder key is enough:
jq '.llamacpp = {type: "api_key", key: "local"}' ~/.pi/sandbox-agent/auth.json > a.json && mv a.json ~/.pi/sandbox-agent/auth.json
./pi-sandbox -m llamacpp/local -p 8103 -i --job x --repo ~/code/game --prompt "…"
```

A model with vision needs its projector loaded (`--mmproj`) and `"input": ["text", "image"]`, or pi will
not send it images.

The work root defaults to `/private/tmp`, which a reboot clears, so fetch the branches back first.

## If a job deletes its work

A job's commits survive even an `rm -rf` of its clone: the sandbox refuses deleting or rewriting anything
in the clone's `.git/objects` (git's own temp and lock files aside) and deleting the clone folder itself.
To get commits back after the working files are gone:

```bash
mkdir rescue && git -C rescue init -q && cp -R <clone>/.git/objects/. rescue/.git/objects/
git -C rescue fsck --lost-found   # lists the dangling commits; git -C rescue log <sha> to read one
```

An explicit `git gc` fails inside a job for the same reason; `pi-sandbox` turns automatic gc off on each clone.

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
