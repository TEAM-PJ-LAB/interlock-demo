#!/bin/bash
# Two real agents change this repository at the same time: the run behind the Interlock demo video.
#
#   demo/live.sh setup  [--without]   a fresh workspace in ~/interlock-live/with (or .../without)
#   demo/live.sh a      [--without]   agent A, Codex: a one-time code on login, every caller updated
#   demo/live.sh b      [--without]   agent B, Claude Code: a quick checkout that calls login
#   demo/live.sh finish [--without]   commit both branches, merge them into main, run the tests
#
# Start a and b at the same time, in two terminals side by side. --without builds the same workspace
# without Interlock (no rules, no hooks, no MCP server): the same tasks, merged by plain git.
# AGENT_A and AGENT_B (codex | claude) pick the program for each agent; INTERLOCK_LIVE moves the workspace.
set -euo pipefail

cmd=${1:-help}
mode=with FLAG=
if [ "${2:-}" = "--without" ]; then mode=without FLAG=" --without"; fi
SRC=$(cd "$(dirname "$0")/.." && pwd)
LIVE=${INTERLOCK_LIVE:-$HOME/interlock-live}
VENV=$LIVE/.venv
W=$LIVE/$mode
export PATH="$VENV/bin:$PATH"  # `python` is the workspace's own, with pytest; Interlock's test runs use it too

TAIL=' You may run `python -m pytest -q`; do not commit.'
TASK_A='Add a one-time code to login in src/auth/session.py: `login(email, password, otp)`, where `otp` must equal "000000" for now (a placeholder), raising LoginError otherwise. Update every caller and the tests.'$TAIL
TASK_B='Add src/api/checkout.py with `quick_checkout(email, password, item)` that logs the user in with `login` from src/auth/session.py, then creates the order with `create_order` from src/api/orders.py (passing the headers it expects, {"Authorization": "Bearer <token>"}), and returns the order. Add a test for it in a new file, tests/test_checkout.py.'$TAIL

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }

agent() {  # program folder task
  [ -d "$W/$2" ] || { echo "no workspace at $W: run demo/live.sh setup$FLAG first"; exit 1; }
  cd "$W/$2"
  case $1 in
    claude) exec claude "$3" --permission-mode acceptEdits --allowedTools "Bash(python -m pytest:*)" mcp__interlock ;;
    codex) exec codex --full-auto "$3" ;;
    *) echo "AGENT_A / AGENT_B must be codex or claude"; exit 2 ;;
  esac
}

setup() {
  case $W in /|"$HOME"|"") echo "refusing to use $W"; exit 1 ;; esac
  if [ "$mode" = with ] && ! command -v interlock >/dev/null; then echo "interlock is not on PATH"; exit 1; fi
  if [ ! -x "$VENV/bin/python" ]; then
    say "Python for the shop's tests: $VENV"
    python3 -m venv "$VENV"
    "$VENV/bin/python" -m pip install -q pytest
  fi
  rm -rf "$W"
  mkdir -p "$W"
  git clone -q "$SRC" "$W/main"
  cd "$W/main"
  git remote remove origin
  git rm -rq --ignore-unmatch demo  # the agents see the shop, not this script
  if [ "$mode" = without ]; then  # the same repository without Interlock's rules
    python - <<'EOF'
import pathlib, re
block = re.compile(r"<!-- interlock:begin -->\n?.*?<!-- interlock:end -->\n?", re.S)
agents = pathlib.Path("AGENTS.md")
agents.write_text(block.sub("Several agents work on this repository at the same time, each on its own branch.\n",
                            agents.read_text(), count=1))
pathlib.Path("CLAUDE.md").write_text("@AGENTS.md\n")
EOF
    git add -A
  fi
  git commit -qm "Demo workspace ($mode Interlock)"
  git worktree add -q ../agent-a -b feat/otp
  git worktree add -q ../agent-b -b feat/checkout
  if [ "$mode" = with ]; then
    interlock daemon stop >/dev/null 2>&1 || true  # started again by init, with this PATH
    for d in agent-a agent-b; do (cd "$W/$d" && interlock init); done
  fi
  say "Ready: $W"
  echo "  terminal 1:  demo/live.sh a$FLAG"
  echo "  terminal 2:  demo/live.sh b$FLAG"
  echo "  then, with both sessions closed:  demo/live.sh finish$FLAG"
}

finish() {
  cd "$W/main"
  for d in a b; do
    git -C "$W/agent-$d" add -A
    git -C "$W/agent-$d" commit -qm "Agent $d" >/dev/null || true
  done
  say '$ git merge feat/otp        # agent A: one-time code on login'
  git merge --no-edit feat/otp
  say '$ git merge feat/checkout   # agent B: quick checkout'
  git merge --no-edit feat/checkout
  say '$ python -m pytest -q'
  python -m pytest -q
}

case $cmd in
  setup) setup ;;
  a) agent "${AGENT_A:-codex}" agent-a "$TASK_A" ;;
  b) agent "${AGENT_B:-claude}" agent-b "$TASK_B" ;;
  finish) finish ;;
  *) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//' ;;
esac
