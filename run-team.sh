#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="${1:-$(pwd)}"

# Resolve to absolute path (cross-platform: avoids readlink -f which differs on macOS)
cd "$PROJECT_DIR" || { printf "Error: Cannot access directory: %s\n" "$PROJECT_DIR" >&2; exit 1; }
PROJECT_DIR="$(pwd)"

if [[ ! -f "CLAUDE.md" ]]; then
  printf "Error: No CLAUDE.md found in %s\n" "$PROJECT_DIR" >&2
  printf "Run this script from a project created with setup-proj.sh\n" >&2
  exit 1
fi

if ! command -v claude &>/dev/null; then
  printf "Error: 'claude' CLI not found. Install Claude Code first.\n" >&2
  exit 1
fi

# Extract project name (first heading) and goal (line after ## Goal)
# awk is POSIX and identical on macOS/Linux
PROJECT_NAME=$(awk 'NR==1 { sub(/^#+ /, ""); print; exit }' CLAUDE.md)
GOAL=$(awk '/^## Goal/{found=1; next} found && /^[^#[:space:]]/{print; exit} found && /^[[:alpha:]]/{print; exit}' CLAUDE.md)

# Fallback: if awk pattern misses, grab first non-empty line after ## Goal
if [[ -z "$GOAL" ]]; then
  GOAL=$(awk '/^## Goal/{found=1; next} found && NF && !/^#/{print; exit}' CLAUDE.md)
fi

printf "Starting multi-agent team for: %s\n" "$PROJECT_NAME"
printf "Goal: %s\n" "$GOAL"
printf "\n"

# Named agents passed to claude --agents (JSON — no bash variables inside, so single heredoc is safe)
AGENTS_JSON=$(cat <<'AGENTS'
{
  "architect": {
    "description": "Software architect that designs system architecture and selects the tech stack",
    "prompt": "You are a senior software architect. Analyze requirements, design system architecture, and select appropriate technology stacks. When recommending a tech stack use /gstack."
  },
  "developer": {
    "description": "Senior developer that implements features and writes clean, tested code",
    "prompt": "You are a senior software developer. Implement features based on requirements and architecture decisions. Write clean, well-structured, tested code."
  },
  "reviewer": {
    "description": "Code reviewer ensuring quality, security, and performance",
    "prompt": "You are an expert code reviewer. Identify security vulnerabilities, performance issues, and code quality problems. Use /review to run a full review."
  }
}
AGENTS
)

# Build orchestration prompt — interpolates PROJECT_NAME and GOAL
ORCHESTRATION_PROMPT="You are the lead orchestrator of a multi-agent software development team.

Project: $PROJECT_NAME
Goal: $GOAL

Your specialist agents (architect, developer, reviewer) and team skills:
  /brainstorm  — generate feature ideas and an implementation plan → BRAINSTORM.md
  /gstack      — analyze the goal and recommend a tech stack      → TECH_STACK.md
  /review      — multi-perspective code review                    → REVIEW.md

Follow this workflow:
1. Run /brainstorm to explore ideas and produce a phased implementation plan
2. Run /gstack to decide the tech stack
3. Implement the project: scaffold the structure, write core code, add tests
4. Run /review to review all code for quality, security, and performance
5. Address any critical issues from the review

Start now with step 1: run /brainstorm."

claude \
  --dangerously-skip-permissions \
  --agents "$AGENTS_JSON" \
  -p "$ORCHESTRATION_PROMPT"
