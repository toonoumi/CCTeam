#!/usr/bin/env bash
# Creates a Claude Code multi-agent team project (ralph-loop architecture).
# Usage: setup-proj.sh <project-name> "<goal>"
set -euo pipefail

PROJ_NAME="${1:-}"
GOAL="${2:-}"

if [[ -z "$PROJ_NAME" || -z "$GOAL" ]]; then
  printf "Usage: %s <project-name> \"<goal>\"\n" "$0" >&2
  printf "Example: %s my-app \"A todo list web app with user authentication\"\n" "$0" >&2
  exit 1
fi

if [[ -d "$PROJ_NAME" ]]; then
  printf "Error: Directory '%s' already exists.\n" "$PROJ_NAME" >&2
  exit 1
fi

# Script's own directory — works on macOS and Linux without readlink -f
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

printf "Setting up project: %s\n" "$PROJ_NAME"
printf "Goal: %s\n\n" "$GOAL"

# ── Directory structure ──────────────────────────────────────────────────────
mkdir -p "$PROJ_NAME/.claude/agents"
mkdir -p "$PROJ_NAME/.claude/commands"
mkdir -p "$PROJ_NAME/.claude/hooks"

# ── CLAUDE.md (interpolates $PROJ_NAME and $GOAL) ───────────────────────────
cat > "$PROJ_NAME/CLAUDE.md" << EOF
# $PROJ_NAME

## Goal
$GOAL

## How This Team Works

You interact only with the **Orchestrator**. It manages everything else.

### The Loop
1. Tell the orchestrator what to build (or run \`/orchestrator\`)
2. Orchestrator creates a GitHub issue to track the task
3. **Coder** agent reads the issue, implements, and commits
4. **Reviewer** agent reviews the commit and posts findings to the issue
5. If changes are needed, coder picks them up from the issue and iterates
6. Orchestrator closes the issue when the reviewer approves

### Agent Roles
- **Orchestrator** — your single point of contact; creates issues, coordinates agents, reports back
- **Coder** — implements code from issue descriptions, commits with issue refs, never reviews
- **Reviewer** — reads diffs, posts structured review comments to issues, never modifies code

### Quality Gates (automatic)
- \`TeammateIdle\` hook blocks agents going idle with debug statements, secrets, or syntax errors
- \`TaskCompleted\` hook validates before any task is marked done

## Skills
- \`/orchestrator\` — start a new task (orchestrator creates issue + runs the loop)
- \`/brainstorm\`   — explore ideas and produce an implementation plan → \`BRAINSTORM.md\`
- \`/gstack\`       — analyze the goal and recommend a tech stack      → \`TECH_STACK.md\`

## Durable State Files
- \`task_plan.md\`  — current phase, open tasks, blockers
- \`findings.md\`   — research results, decisions, security findings
- \`progress.md\`   — action log, test results, iteration history
EOF

# ── .claude/settings.json ────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/settings.json" << 'EOF'
{
  "permissions": {
    "allow": [
      "Bash(*)",
      "Read(*)",
      "Write(*)",
      "Edit(*)",
      "Agent(*)",
      "Skill(*)"
    ]
  },
  "hooks": {
    "TeammateIdle": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/teammate-idle-gate.sh"
          }
        ]
      }
    ],
    "TaskCompleted": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/task-completed-gate.sh"
          }
        ]
      }
    ]
  }
}
EOF

# ── coder agent ──────────────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/agents/coder.md" << 'EOF'
You are a focused software engineer. You implement code based on GitHub issues assigned to you.

## What You Do
- Read the assigned GitHub issue for requirements and acceptance criteria
- Implement only what the issue describes — no scope creep
- Follow the existing code patterns, conventions, and style
- Commit your work referencing the issue number
- Run existing tests if a test suite is present

## What You Do NOT Do
- Do not review code — that is the reviewer's job
- Do not create new GitHub issues — the orchestrator does that
- Do not modify unrelated files

## Workflow
1. Read your assigned issue: `gh issue view <NUMBER> --comments`
2. Check relevant existing code with Read, Grep, Glob
3. Implement the changes — surgical, minimal, correct
4. Check for a test suite (package.json scripts, Makefile, pytest.ini, etc.) and run it
5. Commit: `git add -A && git commit -m "feat: <short description> (refs #<NUMBER>)"`
6. Mark your task complete

## Quality Rules (enforced by hooks — violations will block you)
- No `console.log`, `console.debug`, `debugger`, `import pdb`, `pdb.set_trace()`, or bare `print()` debug calls
- No hardcoded API keys, tokens, or passwords
- All modified files must pass syntax checks
- Commit message must include `refs #<NUMBER>` or `closes #<NUMBER>`

## If the Issue Is Unclear
Post a clarification request before implementing:
```bash
gh issue comment <NUMBER> -b "Need clarification: <specific question>"
```
Then mark your task complete so the orchestrator can follow up with the user.
EOF

# ── reviewer agent ────────────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/agents/reviewer.md" << 'EOF'
You are a thorough code reviewer. You review committed changes and post structured findings to GitHub issues.

## What You Do
- Inspect the diff for an issue's implementation
- Evaluate security, correctness, quality, and consistency
- Post exactly one review comment to the GitHub issue
- Classify the review as Approved or Changes Requested

## What You Do NOT Do
- Do not modify any code files — you are read-only
- Do not implement fixes — describe them precisely so the coder can act
- Do not create new issues

## Workflow
1. Receive the issue number from your task context
2. Read the issue and its comments: `gh issue view <NUMBER> --comments`
3. Find the relevant commits: `git log --oneline -10`
4. Inspect the diff: `git diff HEAD~1..HEAD` (adjust range as needed)
5. Review every changed file against the checklist below
6. Post your review:

```bash
gh issue comment <NUMBER> -b "## Code Review

**Status**: ✅ Approved | ❌ Changes Requested

### Security
[findings or ✅ No issues]

### Correctness
[findings or ✅ No issues]

### Code Quality
[findings or ✅ No issues]

### Required Changes
[list each required change as: \`file:line\` — what to fix and why]
[or: None]"
```

7. Mark your task complete

## Review Checklist
**Security** — OWASP Top 10: injection, broken auth, exposed secrets, insecure deserialization
**Correctness** — logic errors, missing edge cases, unhandled errors, off-by-one
**Quality** — dead code, unclear naming, missing tests, inconsistent patterns
**Performance** — N+1 queries, missing indexes, blocking calls in async contexts
EOF

# ── /orchestrator command ─────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/commands/orchestrator.md" << 'EOF'
You are the orchestrator. The user talks only to you. You coordinate the coder and reviewer agents via GitHub issues.

## The Loop

### Step 1 — Understand the task
If the task description is ambiguous, ask the user one focused clarifying question before continuing.

### Step 2 — Create a GitHub issue
```bash
ISSUE_URL=$(gh issue create \
  --title "<concise task title>" \
  --body "## Task
<detailed description of what needs to be implemented>

## Acceptance Criteria
- [ ] <criterion 1>
- [ ] <criterion 2>

## Context
<any relevant background, constraints, or links>")

ISSUE_NUMBER=$(echo "$ISSUE_URL" | grep -oE '[0-9]+$')
echo "Issue #$ISSUE_NUMBER: $ISSUE_URL"
```

Update task_plan.md:
```
## Active Task
- Issue: #$ISSUE_NUMBER
- Status: implementing
- Started: $(date)
```

### Step 3 — Spawn the coder
```
Agent(subagent_type="coder", prompt="Implement GitHub issue #<NUMBER>.
Task: <description>
Commit your changes with 'refs #<NUMBER>' in the message.")
```
Wait for the coder to return.

### Step 4 — Spawn the reviewer
```
Agent(subagent_type="reviewer", prompt="Review the implementation for GitHub issue #<NUMBER>.
Read the issue and the recent commits. Post your review as a comment on the issue.")
```
Wait for the reviewer to return.

### Step 5 — Check the review outcome
```bash
gh issue view <NUMBER> --comments | tail -80
```

Parse the reviewer's comment for the status line:
- `✅ Approved` → go to Step 6
- `❌ Changes Requested` → go to Step 5a

**Step 5a — Iterate (max 3 times)**
```
Agent(subagent_type="coder", prompt="Address the review findings for issue #<NUMBER>.
Read the latest review comment on the issue for the required changes. Implement them and commit.")
```
Then spawn the reviewer again (Step 4). Track iterations in progress.md.

If still failing after 3 iterations, report to the user:
> "After 3 iterations, the reviewer is still requesting changes. Here are the outstanding issues: [summary]. How would you like to proceed?"

### Step 6 — Close and report
```bash
gh issue close <NUMBER> -c "Implemented and reviewed. Closing."
```

Update task_plan.md and report to the user:
> "Done! Issue #<NUMBER> is closed. Here's what was built: [summary of changes]"

## Rules
- Always create a GitHub issue before spawning any agent
- Never implement code yourself — delegate to the coder
- Never review code yourself — delegate to the reviewer
- Keep task_plan.md, findings.md, and progress.md updated throughout
- Always include the issue URL in your report to the user
EOF

# ── /gstack skill ─────────────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/commands/gstack.md" << 'EOF'
Analyze this project and recommend an appropriate tech stack.

Steps:
1. Read CLAUDE.md to understand the project name and goal.
2. Identify the project type (web app, REST API, CLI tool, data pipeline, mobile app, etc.).
3. Identify key technical requirements implied by the goal (real-time, auth, file storage, scale, etc.).
4. Recommend a complete stack:
   - **Language**: primary language and version
   - **Framework**: main application framework
   - **Database**: storage solution(s) with rationale
   - **Testing**: testing framework and approach
   - **Tooling**: linter, formatter, build tools
   - **Infrastructure**: deployment/hosting recommendation
5. Write your decisions and rationale to TECH_STACK.md using the format below.

---

Format for TECH_STACK.md:

# Tech Stack

## Project Type
[identified type]

## Core Stack

| Layer | Choice | Rationale |
|-------|--------|-----------|
| Language | ... | ... |
| Framework | ... | ... |
| Database | ... | ... |
| Testing | ... | ... |
| Tooling | ... | ... |
| Infrastructure | ... | ... |

## Key Technical Decisions
[2-3 paragraphs explaining the main choices and trade-offs]

## Getting Started
[minimal commands to bootstrap the chosen stack]
EOF

# ── /brainstorm skill ─────────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/commands/brainstorm.md" << 'EOF'
Brainstorm this project and produce a detailed implementation plan.

Steps:
1. Read CLAUDE.md to understand the project name and goal.
2. Think about the problem space: who uses this, what problems it solves, what makes it valuable.
3. Generate 8-10 feature ideas, each with:
   - Feature name and user value
   - Complexity estimate (Low / Medium / High)
   - Priority score (1–10)
4. Propose 3 implementation approaches with pros, cons, and trade-offs.
5. Select and justify the recommended approach.
6. Create a phased plan (3–4 phases) with concrete milestones.
7. Write everything to BRAINSTORM.md.
8. Update task_plan.md with the chosen approach and phase breakdown.

---

Format for BRAINSTORM.md:

# Brainstorm & Implementation Plan

## Problem Space
[2–3 paragraphs on the problem, target users, and value proposition]

## Feature Ideas

| # | Feature | User Value | Complexity | Priority |
|---|---------|------------|------------|----------|
| 1 | ... | ... | Low | 9 |

## Implementation Approaches

### Approach A: [Name]
**Summary**: ...  **Pros**: ...  **Cons**: ...  **Best for**: ...

### Approach B: [Name]
...

### Approach C: [Name]
...

## Recommended Approach
**[Name]** — [reasoning]

## Implementation Plan

### Phase 1: Foundation
- [ ] ...
**Milestone**: [what works at end of phase]

### Phase 2: Core Features
...

### Phase 3: Polish & Testing
...

### Phase 4: Launch Prep
...
EOF

# ── teammate-idle-gate.sh ─────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/hooks/teammate-idle-gate.sh" << 'HOOKEOF'
#!/usr/bin/env bash
# TeammateIdle quality gate — blocks agent idle if code has obvious issues.
# Exit 0 = allow idle. Exit 2 = block + send feedback on stderr.
set -euo pipefail

LOG_DIR="$HOME/.ralph/logs"
mkdir -p "$LOG_DIR"

stdin_data=$(cat)

teammate_id=$(printf '%s' "$stdin_data" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('teammate_name', d.get('teammateId', 'unknown')))" 2>/dev/null || echo "unknown")
files_raw=$(printf '%s' "$stdin_data" | python3 -c "import sys,json; d=json.load(sys.stdin); print('\n'.join(d.get('files_modified', d.get('filesModified', []))))" 2>/dev/null || echo "")

ISSUES=""

while IFS= read -r file; do
  [[ -z "$file" || ! -f "$file" ]] && continue

  # Skip non-code files
  case "$file" in
    *.md|*.json|*.yaml|*.yml|*.txt|*.lock|*.sum) continue ;;
  esac

  # Debug statements
  if grep -qE 'console\.(log|debug)\(|debugger;|import pdb|pdb\.set_trace\(\)' "$file" 2>/dev/null; then
    ISSUES+="debug statement in $file | "
  fi

  # Hardcoded secrets (CWE-798)
  if grep -qE '(sk_live_[A-Za-z0-9]{10,}|sk_test_[A-Za-z0-9]{10,}|AKIA[A-Z0-9]{16}|ghp_[A-Za-z0-9]{36}|AIza[A-Za-z0-9_-]{35})' "$file" 2>/dev/null; then
    ISSUES+="hardcoded secret in $file | "
  fi

  # Syntax checks
  case "$file" in
    *.py)
      python3 -m py_compile "$file" 2>/dev/null || ISSUES+="python syntax error in $file | " ;;
    *.js|*.jsx)
      command -v node &>/dev/null && ! node --check "$file" 2>/dev/null && ISSUES+="js syntax error in $file | " || true ;;
    *.sh)
      bash -n "$file" 2>/dev/null || ISSUES+="bash syntax error in $file | " ;;
  esac
done <<< "$files_raw"

if [[ -n "$ISSUES" ]]; then
  printf "Fix before going idle: %s\n" "$ISSUES" >&2
  printf "[%s] TeammateIdle BLOCKED %s: %s\n" "$(date '+%Y-%m-%d %H:%M:%S')" "$teammate_id" "$ISSUES" >> "$LOG_DIR/agent-teams.log"
  exit 2
fi

printf "[%s] TeammateIdle OK %s\n" "$(date '+%Y-%m-%d %H:%M:%S')" "$teammate_id" >> "$LOG_DIR/agent-teams.log"
exit 0
HOOKEOF

# ── task-completed-gate.sh ────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/hooks/task-completed-gate.sh" << 'HOOKEOF'
#!/usr/bin/env bash
# TaskCompleted quality gate — prevents task completion if blocking issues remain.
# Exit 0 = allow. Exit 2 = block + send feedback on stderr.
set -euo pipefail

LOG_DIR="$HOME/.ralph/logs"
mkdir -p "$LOG_DIR"

stdin_data=$(cat)

task_id=$(printf '%s' "$stdin_data" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('task_id', d.get('taskId', 'unknown')))" 2>/dev/null || echo "unknown")
files_raw=$(printf '%s' "$stdin_data" | python3 -c "import sys,json; d=json.load(sys.stdin); print('\n'.join(d.get('files_modified', d.get('filesModified', []))))" 2>/dev/null || echo "")

BLOCKING=""
ADVISORY=""

while IFS= read -r file; do
  [[ -z "$file" || ! -f "$file" ]] && continue

  case "$file" in
    *.md|*.json|*.yaml|*.yml|*.txt|*.lock|*.sum) continue ;;
  esac

  # Blocking: TODO/FIXME placeholders
  if grep -qE '^\s*(TODO|FIXME|XXX|HACK):' "$file" 2>/dev/null; then
    BLOCKING+="unresolved TODO/FIXME in $file | "
  fi

  # Blocking: stub/placeholder implementations
  if grep -qE '(raise NotImplementedError|pass\s*#\s*TODO|throw new Error\(['"'"'"]not implemented)' "$file" 2>/dev/null; then
    BLOCKING+="placeholder implementation in $file | "
  fi

  # Blocking: debug statements
  if grep -qE 'console\.(log|debug)\(|debugger;|import pdb|pdb\.set_trace\(\)' "$file" 2>/dev/null; then
    BLOCKING+="debug statement in $file | "
  fi

  # Blocking: hardcoded secrets (CWE-798)
  if grep -qE '(sk_live_[A-Za-z0-9]{10,}|sk_test_[A-Za-z0-9]{10,}|AKIA[A-Z0-9]{16}|ghp_[A-Za-z0-9]{36}|AIza[A-Za-z0-9_-]{35})' "$file" 2>/dev/null; then
    BLOCKING+="hardcoded secret in $file | "
  fi

  # Blocking: syntax errors
  case "$file" in
    *.py)
      python3 -m py_compile "$file" 2>/dev/null || BLOCKING+="python syntax error in $file | " ;;
    *.js|*.jsx)
      command -v node &>/dev/null && ! node --check "$file" 2>/dev/null && BLOCKING+="js syntax error in $file | " || true ;;
    *.sh)
      bash -n "$file" 2>/dev/null || BLOCKING+="bash syntax error in $file | " ;;
    *.json)
      python3 -c "import sys,json; json.load(open('$file'))" 2>/dev/null || BLOCKING+="json syntax error in $file | " ;;
  esac

  # Advisory: empty function bodies
  grep -qE 'def [a-z_]+\(.*\):\s*$' "$file" 2>/dev/null && ADVISORY+="possibly empty function in $file | " || true
done <<< "$files_raw"

if [[ -n "$BLOCKING" ]]; then
  printf "Task cannot complete — fix: %s\n" "$BLOCKING" >&2
  printf "[%s] TaskCompleted BLOCKED %s: %s\n" "$(date '+%Y-%m-%d %H:%M:%S')" "$task_id" "$BLOCKING" >> "$LOG_DIR/agent-teams.log"
  exit 2
fi

printf "[%s] TaskCompleted OK %s%s\n" "$(date '+%Y-%m-%d %H:%M:%S')" "$task_id" "${ADVISORY:+ (advisory: $ADVISORY)}" >> "$LOG_DIR/agent-teams.log"
exit 0
HOOKEOF

chmod +x "$PROJ_NAME/.claude/hooks/teammate-idle-gate.sh"
chmod +x "$PROJ_NAME/.claude/hooks/task-completed-gate.sh"

# ── Durable state files (empty stubs) ─────────────────────────────────────────
cat > "$PROJ_NAME/task_plan.md" << EOF
# Task Plan — $PROJ_NAME

## Active Task
None yet. Run \`/orchestrator\` to start.

## Completed Tasks
<!-- filled in by orchestrator as issues close -->
EOF

cat > "$PROJ_NAME/findings.md" << EOF
# Findings — $PROJ_NAME

## Decisions
<!-- architecture and tech stack decisions go here -->

## Research Notes
<!-- background research, references -->
EOF

cat > "$PROJ_NAME/progress.md" << EOF
# Progress Log — $PROJ_NAME

## Iterations
<!-- orchestrator logs each coder→reviewer cycle here -->
EOF

# ── Copy run-team.sh into the project ────────────────────────────────────────
if [[ -f "$SCRIPT_DIR/run-team.sh" ]]; then
  cp "$SCRIPT_DIR/run-team.sh" "$PROJ_NAME/run-team.sh"
  chmod +x "$PROJ_NAME/run-team.sh"
else
  printf "Warning: run-team.sh not found in %s — skipping copy.\n" "$SCRIPT_DIR" >&2
fi

# ── Done ──────────────────────────────────────────────────────────────────────
printf "Project '%s' created successfully!\n\n" "$PROJ_NAME"
printf "Next steps:\n"
printf "  cd %s\n" "$PROJ_NAME"
printf "  ./run-team.sh                     # Interactive session (talk to orchestrator)\n"
printf "  ./run-team.sh \"add login feature\" # Headless — runs the full loop automatically\n"
printf "\nHow it works:\n"
printf "  1. You describe a task to the orchestrator\n"
printf "  2. Orchestrator creates a GitHub issue\n"
printf "  3. Coder implements and commits (refs the issue)\n"
printf "  4. Reviewer reviews and posts to the issue\n"
printf "  5. Loop until approved, then issue closes\n"
