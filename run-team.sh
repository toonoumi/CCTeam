#!/usr/bin/env bash
# Starts the multi-agent team for a CCTeam project.
# Interactive (talk to orchestrator):  ./run-team.sh
# Headless (run full loop):            ./run-team.sh "add login feature"
set -euo pipefail

PROJECT_DIR="${PROJECT_DIR:-$(pwd)}"
TASK="${1:-}"

cd "$PROJECT_DIR" || { printf "Error: Cannot access %s\n" "$PROJECT_DIR" >&2; exit 1; }
PROJECT_DIR="$(pwd)"

if [[ ! -f "CLAUDE.md" ]]; then
  printf "Error: No CLAUDE.md in %s — run this from a project created with setup-proj.sh\n" "$PROJECT_DIR" >&2
  exit 1
fi

if ! command -v claude &>/dev/null; then
  printf "Error: 'claude' CLI not found. Install Claude Code: https://claude.ai/code\n" >&2
  exit 1
fi

# Extract project name and goal from CLAUDE.md (portable awk)
PROJECT_NAME=$(awk 'NR==1 { sub(/^#+ /, ""); print; exit }' CLAUDE.md)
GOAL=$(awk '/^## Goal/{found=1; next} found && NF && !/^#/{print; exit}' CLAUDE.md)

printf "Project : %s\n" "$PROJECT_NAME"
printf "Goal    : %s\n\n" "$GOAL"

if [[ -n "$TASK" ]]; then
  # ── Headless mode: run the orchestrator loop for a specific task ─────────
  printf "Running orchestrator for: %s\n\n" "$TASK"
  exec claude \
    --dangerously-skip-permissions \
    -p "/orchestrator $TASK"
else
  # ── Interactive mode: open a session; user talks to the orchestrator ─────
  printf "Starting interactive session. Talk to the orchestrator.\n"
  printf "Type /orchestrator <task description> to begin.\n\n"
  exec claude --dangerously-skip-permissions
fi
