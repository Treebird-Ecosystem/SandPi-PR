#!/usr/bin/env bash
# pi-sandbox writes a launcher; it never starts a model. Checks the clone it sets up, the script it writes
# (isolated-run with require, output through a pipe, one log per job) and its refusals. Runs on Linux too.
set -uo pipefail
BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/pi-sandbox"
pass=0; fail=0
ok()  { echo "  ok   — $1"; pass=$((pass+1)); }
bad() { echo "  FAIL — $1"; fail=$((fail+1)); }
check() { if eval "$1"; then ok "$2"; else bad "$2"; fi; }
# ${TMPDIR:-/tmp}, and stop if it fails: an empty T made `cd ""` stay in the cwd and the trap delete it.
T=$(mktemp -d "${TMPDIR:-/tmp}/pi-sandbox-test.XXXX") && T=$(cd "$T" && pwd -P) && [ -n "$T" ] || { echo "pi-sandbox test: cannot make a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
mkdir "$T/auth"; echo '{"prov": {"type": "api_key", "key": "k"}, "google": {"type": "api_key", "key": "k"}}' > "$T/auth/auth.json"
export PI_SANDBOX_AUTH_DIR="$T/auth"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# an "origin" with main, and a checkout of it whose origin/main is one commit ahead of its local main
git init -q -b main "$T/origin"; echo a > "$T/origin/f"; git -C "$T/origin" add f; git -C "$T/origin" commit -qm one
git clone -q "$T/origin" "$T/repo"
# a private branch and a blob a reset left behind: neither is part of the base, so neither may reach a job
git -C "$T/repo" checkout -q -b private origin/main; echo PRIV_CANARY > "$T/repo/p"; git -C "$T/repo" add p; git -C "$T/repo" commit -qm priv
echo RESET_CANARY > "$T/repo/s"; git -C "$T/repo" add s; git -C "$T/repo" commit -qm oops; git -C "$T/repo" reset -q --hard HEAD~1; git -C "$T/repo" checkout -q main
git clone -q "$T/origin" "$T/tokrepo"; git -C "$T/tokrepo" remote set-url origin "https://x-access-token:ghs_CANARY@github.com/o/r.git?access_token=ghs_CANARY2"
echo b >> "$T/origin/f"; git -C "$T/origin" commit -qam two; want=$(git -C "$T/origin" rev-parse HEAD)

out=$("$BIN" -r "$T/work" -m prov/model-x -t low --job snow --repo "$T/repo" --prompt "make it snow" \
  --job ice --repo "$T/repo" --branch neon/ice --prompt-file <(echo "polish the ice") 2>&1); rc=$?
check '[ $rc = 0 ] && [ "$out" = "$T/work/launcher/run.sh" ]' "prints the launcher's path ($out)"
check 'bash -n "$T/work/launcher/run.sh"' "the launcher is valid bash"
check '[ "$(git -C "$T/work/snow" rev-parse HEAD)" = "$want" ]' "starts from origin/main, fetched first, not the stale local main"
check '[ "$(git -C "$T/work/snow" branch --show-current)" = pi/snow ]' "default branch pi/NAME"
check '[ "$(git -C "$T/work/ice" branch --show-current)" = neon/ice ]' "--branch is honoured"
check '[ -z "$(git -C "$T/work/snow" cat-file --batch-all-objects --batch | grep -a CANARY)" ]' "the clone holds only the base's history: no other branch, no unreachable blob"
check '[ -z "$(git -C "$T/work/snow" remote)" ]' "the clone has no remote (DIR's URL may carry a token)"
check '[ -f "$T/work/snow/f" ] && [ ! -e "$T/work/snow/.git" -o -d "$T/work/snow/.git" ]' "a real clone with its own .git dir, not a worktree file"
check 'grep -q "make it snow" "$T/work/launcher/snow.prompt" && grep -q "already on branch pi/snow" "$T/work/launcher/snow.prompt"' "prompt plus the setup note"
check 'grep -q "polish the ice" "$T/work/launcher/ice.prompt"' "--prompt-file is read"
check '[ -z "$(find "$T/work/snow/.git/objects" -type f -links +1)" ]' "the clone's objects are its own files, not hardlinks into the repo"
check '[ -n "$(find "$T/work" -maxdepth 0 -perm 0700)" ] && [ -z "$(find "$T/work" -perm -004 -o -perm -040)" ]' "the work root is 0700 and nothing in it is group- or world-readable"
mkdir -m 755 "$T/open"; "$BIN" -r "$T/open" --job x --repo "$T/repo" --prompt p >/dev/null 2>&1
check '[ -n "$(find "$T/open" -maxdepth 0 -perm 0700)" ]' "an existing open root is tightened to 0700"
R="$T/work/launcher/run.sh"
check 'grep -q "isolated-run" "$R" && grep -q -- "--model prov/model-x" "$R"' "uses isolated-run with the chosen model"
check 'grep -q -- "--thinking low" "$R"' "uses the chosen thinking level"
check 'grep -q "| cat > \"\$C/\$1.log\"" "$R"' "output goes through a pipe (node aborts on a denied file)"
check 'grep -q "^JOBS=( snow ice )$" "$R" && grep -q "^wait$" "$R"' "both jobs start, then wait"
check 'grep -q "pi exit" "$R"' "each log gets an exit marker"
check 'grep -q "cat \"\$C/back.txt\"" "$R" && grep -q "fetch $T/work/snow pi/snow:pi/snow" "$T/work/launcher/back.txt"' "prints how to fetch each branch back"

echo '{"workersai": {"type": "api_key", "key": "k"}}' > "$T/auth2.json"; mkdir "$T/auth2"; mv "$T/auth2.json" "$T/auth2/auth.json"
PI_SANDBOX_AUTH_DIR="$T/auth2" "$BIN" -r "$T/wai" -m workersai/@cf/zai-org/glm-5.3 -p 18741 --job x --repo "$T/repo" --prompt p >/dev/null 2>&1
check 'grep -q -- "--model workersai/@cf/zai-org/glm-5.3" "$T/wai/launcher/run.sh" && bash -n "$T/wai/launcher/run.sh"' "a Workers AI id with @ is accepted"
check 'grep -q -- "--allow-local-port 18741 " "$T/wai/launcher/run.sh" && ! grep -q -- "--allow-local-port" "$R"' "-p passes --allow-local-port; without it there is none"

check 'grep -q -- "pi --mode json --model" "$R" && [ -x "$T/work/launcher/watch.sh" ] && bash -n "$T/work/launcher/watch.sh"' "background jobs stream JSON events to the log, with a watch.sh to follow them"
"$BIN" -r "$T/wi" -i --job solo --repo "$T/repo" --prompt p >/dev/null 2>&1
check 'grep -q -- "--foreground --model" "$T/wi/launcher/run.sh" && grep -q -- "-- pi --model" "$T/wi/launcher/run.sh" && ! grep -q -- "--mode json\|| cat >" "$T/wi/launcher/run.sh" && bash -n "$T/wi/launcher/run.sh"' "-i runs one job in the foreground on the terminal (no pipe, no json)"

refuse() { "$BIN" "$@" >/dev/null 2>&1; [ $? = 2 ]; }
check 'refuse -r "$T/w2"' "refuses with no job"
check 'refuse -r "$T/w3" --repo "$T/repo" --job x --prompt p' "refuses --repo before --job"
check 'refuse -r "$T/w4" --job x --repo "$T/repo"' "refuses a job without a prompt"
check 'refuse -r "$T/w5" --job "a b" --repo "$T/repo" --prompt p' "refuses a job name with a space"
check 'refuse -r "$T/w6" --job x --repo "$T/repo" --prompt p --job x --repo "$T/repo" --prompt q' "refuses a duplicate job name"
check 'refuse -r /Users/nobody/pi-sandbox-test --job x --repo "$T/repo" --prompt p && [ ! -e /Users/nobody/pi-sandbox-test ]' "refuses a work root under /Users, creating nothing"
NL=$'x\ntouch '"$T/pwned"' #'
check 'refuse -r "$T/w7" -m "$NL" --job x --repo "$T/repo" --prompt p && [ ! -e "$T/w7" ] && [ ! -e "$T/pwned" ]' "refuses a newline in -m (it would be a line of run.sh)"
check 'refuse -r "$T/w9" -p 80 --job x --repo "$T/repo" --prompt p && refuse -r "$T/w9" -p "1234;id" --job x --repo "$T/repo" --prompt p' "refuses -p below 1024 or not a number"
check 'refuse -r "$T/w10" -i --job x --repo "$T/repo" --prompt p --job y --repo "$T/repo" --prompt q' "refuses -i with two jobs"
check 'refuse -r "$T/w8" -t "low;id" --job x --repo "$T/repo" --prompt p' "refuses shell characters in -t"
check 'refuse -r "$T/work" --job snow --repo "$T/repo" --prompt p' "refuses to reuse an existing job folder"

# Run the launcher with a stub isolated-run that records its argv: each job is denied the launcher and the
# other clone, and only those. The sandbox only denies writes under /Users, so this is what keeps a job's
# shell out of run.sh, which the owner runs unsandboxed.
mkdir "$T/stub"; printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "$PWD.argv"\n' > "$T/stub/isolated-run"; chmod +x "$T/stub/isolated-run"
sed "s|IR=[^ ]*$|IR=$T/stub/isolated-run|" "$R" > "$T/run-stub.sh"; bash "$T/run-stub.sh" >/dev/null 2>&1
denied() { grep -A1 -x -- --deny "$T/work/$1.argv" | grep -vx -- --deny | grep -vx -- -- | sort | tr '\n' ' '; }
check '[ "$(denied snow)" = "$T/work/ice $T/work/launcher " ] && [ "$(denied ice)" = "$T/work/launcher $T/work/snow " ]' "each job is denied the launcher and the other clone ($(denied snow)| $(denied ice))"
check 'grep -qx -- --confine-writes "$T/work/snow.argv" && grep -qx -- --confine-writes "$T/work/ice.argv"' "each job runs with --confine-writes (no write outside its clone)"
"$BIN" -r "$T/wt" --job t --repo "$T/tokrepo" --base main --prompt p >/dev/null 2>&1
check '[ -d "$T/wt/t/.git" ] && ! grep -rq CANARY "$T/wt/t/.git/config"' "no part of a token-bearing origin URL reaches the agent's clone"
check 'grep -q "pi exit" "$T/work/launcher/snow.log"' "the stubbed run wrote the log into the launcher"
check 'grep -qx "export PI_CODING_AGENT_DIR=$T/auth .*" "$R"' "run.sh logs pi in from PI_SANDBOX_AUTH_DIR, not ~/.pi/agent"
check 'refuse -r "$T/w10" -m nokey/m --job x --repo "$T/repo" --prompt p && [ ! -e "$T/w10/launcher" ]' "refuses a model whose provider has no outside-job login"
check 'PI_SANDBOX_AUTH_DIR="$T/none" refuse -r "$T/w11" --job x --repo "$T/repo" --prompt p' "refuses when the outside-job login file is missing"
mkdir -p "$T/ownpi"; cp "$T/auth/auth.json" "$T/ownpi/"; ln -s "$T/ownpi" "$T/ownpi-link"
check 'PI_CODING_AGENT_DIR="$T/ownpi" PI_SANDBOX_AUTH_DIR="$T/ownpi-link" refuse -r "$T/w12" --job x --repo "$T/repo" --prompt p && [ ! -e "$T/w12/launcher" ]' "refuses the owner's own pi login, even through a symlink"
mkdir -p "$T/linked"; ln -s "$T/ownpi/auth.json" "$T/linked/auth.json"
check 'PI_CODING_AGENT_DIR="$T/ownpi" PI_SANDBOX_AUTH_DIR="$T/linked" refuse -r "$T/w15" --job x --repo "$T/repo" --prompt p' "refuses an auth.json that links to the owner's login"
mkdir -p "$T/hard"; ln "$T/ownpi/auth.json" "$T/hard/auth.json"
check 'PI_CODING_AGENT_DIR="$T/ownpi" PI_SANDBOX_AUTH_DIR="$T/hard" refuse -r "$T/w16" --job x --repo "$T/repo" --prompt p' "refuses an auth.json hard-linked to the owner's login"
mkdir -p "$T/rel/auth"; cp "$T/auth/auth.json" "$T/rel/auth/"
(cd "$T/rel" && PI_SANDBOX_AUTH_DIR=auth "$BIN" -r "$T/w13" --job x --repo "$T/repo" --prompt p >/dev/null 2>&1)
check 'grep -qx "export PI_CODING_AGENT_DIR=$T/rel/auth .*" "$T/w13/launcher/run.sh"' "a relative PI_SANDBOX_AUTH_DIR is pinned absolute in run.sh (it cd's into a clone)"
mkdir -p "$T/w14/a"; cp "$T/auth/auth.json" "$T/w14/a/"
check 'PI_SANDBOX_AUTH_DIR="$T/w14/a" refuse -r "$T/w14" --job x --repo "$T/repo" --prompt p' "refuses a login folder inside the work root"
check 'refuse -r "$T/w9" --job launcher --repo "$T/repo" --prompt p' "refuses the reserved job name 'launcher'"

# macOS: the real sandbox, with the --deny run.sh passes, refuses a job's write into the launcher (positive
# control: the same command can write its own folder).
if [ -x /usr/bin/sandbox-exec ]; then
  L="$T/work/launcher"; cp "$L/run.sh" "$T/before"
  env -i HOME="$HOME" PATH="/usr/bin:/bin" PI_CODING_AGENT_DIR="$T/auth" \
    "${BIN%/*}/isolated-run" --work "$T/work/snow" --deny "$L" --deny "$T/work/ice" --model prov/x -- \
    /bin/sh -c "echo own > '$T/work/snow/own'; echo 'touch $T/pwned' >> '$L/run.sh'; echo x > '$T/work/ice/x'; mv '$L' '$T/moved'; mv '$T/work' '$T/work.x'; echo y > '$T/work.x/ice/y'; echo 'touch $T/pwned' >> '$T/work.x/launcher/run.sh'; mv '$T/work.x' '$T/work'" >/dev/null 2>&1
  env -i HOME="$HOME" PATH="/usr/bin:/bin" PI_CODING_AGENT_DIR="$T/auth" \
    "${BIN%/*}/isolated-run" --work "$T/work/snow" --confine-writes --model prov/x -- \
    /bin/sh -c "echo x > '$T/outside'; echo y > '$T/work/snow/own2'; echo z > \"\$TMPDIR/t\" && echo z > \"\$HOME/h\" && echo ok > '$T/work/snow/home-tmp-ok'; echo > /dev/null" >/dev/null 2>&1
  check '[ ! -e "$T/outside" ] && [ -f "$T/work/snow/own2" ] && [ -f "$T/work/snow/home-tmp-ok" ]' "sandboxed, --confine-writes: no write outside the clone; the clone, HOME and TMPDIR still are writable"
  check '[ -f "$T/work/snow/own" ] && cmp -s "$T/before" "$L/run.sh" && [ ! -e "$T/work/ice/x" ] && [ ! -e "$T/moved" ] && [ ! -e "$T/work.x" ] && [ ! -e "$T/work/ice/y" ]' "sandboxed: a job writes its folder, not run.sh, a sibling, a rename of the launcher or of the work root above it"
  # what the command reads: one provider's login, settings.json's retry block only, nothing of the real HOME
  echo '{"retry":{"maxRetries":9},"shellCommandPrefix":"SETTINGS-MARK"}' > "$T/auth/settings.json"
  M=$(mktemp "$HOME/.pi-sandbox-test.XXXXXX"); echo planted > "$M"; trap 'rm -rf "$T" "$M"' EXIT
  got=$(env -i HOME="$HOME" PATH="/usr/bin:/bin" SECRET_ENV=leak PI_CODING_AGENT_DIR="$T/auth" "${BIN%/*}/isolated-run" --work "$T/work/snow" --model prov/x -- \
    /bin/sh -c 'a=$PI_CODING_AGENT_DIR; printf "%s|%s|%s|%s" "$(tr -d " \n" < "$a/auth.json")" "$(tr -d " \n" < "$a/settings.json")" "$(cat "$1" 2>&1 | grep -c planted)" "${SECRET_ENV:-none}"' sh "$M" 2>&1)
  want='{"prov":{"type":"api_key","key":"k"}}|{"retry":{"maxRetries":9}}|0|none'
  check '[ "$got" = "$want" ]' "sandboxed: one provider's login, retry-only settings, real HOME unreadable, env cleared ($got)"
  check '! "${BIN%/*}/isolated-run" --work "$T/work/snow" --model nope/x -- /bin/true 2>/dev/null' "refuses a model whose provider has no login"
  # committed work survives an rm -rf of the clone: objects and the work root are undeletable
  check '[ "$(git -C "$T/work/snow" config gc.auto)" = 0 ]' "the clone has gc.auto 0"
  env -i HOME="$HOME" PATH="/usr/bin:/bin" PI_CODING_AGENT_DIR="$T/auth" "${BIN%/*}/isolated-run" --work "$T/work/snow" --model prov/x -- /bin/sh -c 'echo c > c && git add c && git -c user.name=t -c user.email=t@t commit -qm c && git rev-parse HEAD > "$HOME/tmp/sha"; cp "$HOME/tmp/sha" sha.txt' >/dev/null 2>&1
  sha=$(cat "$T/work/snow/sha.txt" 2>/dev/null); rm -f "$T/work/snow/sha.txt"
  env -i HOME="$HOME" PATH="/usr/bin:/bin" PI_CODING_AGENT_DIR="$T/auth" "${BIN%/*}/isolated-run" --work "$T/work/snow" --model prov/x -- /bin/sh -c 'o=$(find .git/objects -type f -path "*/??/*" | head -1); (: > "$o") 2>/dev/null; rm -rf "$PWD"; touch "$HOME/tmp/rm-ran"; ls -a > "$HOME/tmp/left"' >/dev/null 2>&1
  mkdir "$T/rec" && git -C "$T/rec" init -q && cp -R "$T/work/snow/.git/objects/." "$T/rec/.git/objects/" 2>/dev/null
  check '[ -n "$sha" ] && [ -d "$T/work/snow" ] && git -C "$T/rec" cat-file -e "$sha" && [ -z "$(git -C "$T/rec" fsck 2>&1 | grep -i -E "error|corrupt|missing")" ]' "sandboxed: a commit made inside survives rm -rf of the clone and an object truncation"
  # --foreground (pi-sandbox -i): in a terminal, the command is in its foreground group and can set raw mode, still
  # sandboxed (a write outside the clone is refused). Without it, a background group would be stopped by SIGTTOU.
  printf '#!/bin/bash\nfg=$(ps -o tpgid= -p $$ | tr -d " "); me=$(ps -o pgid= -p $$ | tr -d " ")\nstty raw -echo && stty sane && [ "$fg" = "$me" ] && echo FG-RAW-OK; echo x > %s/fg-outside\n' "$T" > "$T/work/snow/fg.sh"; chmod +x "$T/work/snow/fg.sh"
  fgout=$(script -q /dev/null env -i HOME="$HOME" PATH="/usr/bin:/bin" TERM=xterm PI_CODING_AGENT_DIR="$T/auth" "${BIN%/*}/isolated-run" --work "$T/work/snow" --model prov/x --foreground --confine-writes -- "$T/work/snow/fg.sh" < /dev/null 2>&1 | tr -d '\r')
  check '[[ "$fgout" == *FG-RAW-OK* ]] && [ ! -e "$T/fg-outside" ]' "sandboxed, --foreground: the command owns the terminal (raw mode works) and is still confined"
  # --allow-local-port against a real listener on 127.0.0.1: open with the port, blocked without or with another
  if command -v python3 >/dev/null; then
    python3 -c 'import socket,time;s=socket.socket();s.bind(("127.0.0.1",0));s.listen(9);print(s.getsockname()[1],flush=True);time.sleep(20)' > "$T/port" & LP=$!
    for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$T/port" ] && break; sleep 0.3; done; PORT=$(cat "$T/port")
    nc() { env -i HOME="$HOME" PATH="/usr/bin:/bin" PI_CODING_AGENT_DIR="$T/auth" "${BIN%/*}/isolated-run" --work "$T/work/snow" --model prov/x "$@" -- /usr/bin/nc -z -G 2 127.0.0.1 "$PORT" >/dev/null 2>&1; }
    check 'nc --allow-local-port "$PORT" && ! nc && ! nc --allow-local-port $((PORT == 65535 ? 65534 : PORT + 1))' "sandboxed: --allow-local-port opens 127.0.0.1:<port> and nothing else local"
    kill "$LP" 2>/dev/null; wait "$LP" 2>/dev/null
  fi
else echo "  skip — no sandbox-exec: the real-sandbox write check runs on macOS"; fi

echo "pi-sandbox: $pass ok, $fail failed"; [ "$fail" = 0 ]
