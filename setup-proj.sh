#!/usr/bin/env bash
# Creates a Claude Code multi-agent team project.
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
mkdir -p "$PROJ_NAME/.claude/commands"

# ── CLAUDE.md (interpolates $PROJ_NAME and $GOAL) ───────────────────────────
cat > "$PROJ_NAME/CLAUDE.md" << EOF
# $PROJ_NAME

## Goal
$GOAL

## Team
This project uses a multi-agent Claude Code team:

- **Orchestrator** — Coordinates the team and drives the build workflow
- **Architect** — Designs system architecture and selects the tech stack
- **Developer** — Implements features and writes tested code
- **Reviewer** — Ensures code quality, security, and performance

## Available Skills
Run these slash commands during any Claude Code session:

- \`/brainstorm\` — Generate feature ideas and create an implementation plan → \`BRAINSTORM.md\`
- \`/gstack\`     — Analyze the goal and recommend a tech stack              → \`TECH_STACK.md\`
- \`/review\`     — Multi-perspective code review (security, perf, quality)  → \`REVIEW.md\`

## Workflow
1. \`/brainstorm\` — Explore ideas and produce a phased implementation plan
2. \`/gstack\`     — Decide the tech stack
3. Implement core features
4. \`/review\`     — Review and improve code quality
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
  }
}
EOF

# ── /gstack skill ────────────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/commands/gstack.md" << 'EOF'
Analyze this project and recommend an appropriate tech stack.

Steps:
1. Read CLAUDE.md to understand the project name and goal.
2. Identify the project type (web app, REST API, CLI tool, data pipeline, mobile app, etc.).
3. Identify key technical requirements implied by the goal (real-time, auth, file storage, scale, etc.).
4. Recommend a complete stack covering:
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

# ── /review skill ────────────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/commands/review.md" << 'EOF'
Perform a comprehensive code review using parallel specialist agents.

Steps:
1. List all source files, excluding: node_modules/, .git/, dist/, build/,
   __pycache__/, *.pyc, venv/, .venv/, target/, *.class
2. Launch 3 review agents IN PARALLEL using the Agent tool, each with a specific focus:

   **Security Agent** — look for:
   - Injection vulnerabilities (SQL, command, XSS, SSRF)
   - Authentication and authorization flaws
   - Insecure data handling, storage, or transmission
   - Exposed secrets or credentials in code/config
   - Vulnerable or outdated dependencies

   **Performance Agent** — look for:
   - Algorithmic inefficiencies (O(n²) where O(n) is possible, etc.)
   - Unnecessary database queries or N+1 patterns
   - Missing indexes or caching opportunities
   - Memory leaks or excessive allocations
   - Blocking operations in async/concurrent contexts

   **Quality Agent** — look for:
   - Readability and naming clarity
   - Dead code, unused imports, duplicate logic
   - Inadequate or missing error handling
   - Test coverage gaps
   - Inconsistent style or patterns

3. Collect all findings, then write a consolidated report to REVIEW.md.

---

Format for REVIEW.md:

# Code Review Report

## Summary
[1-2 sentence overall assessment]

## Security
### Critical
- **[Issue]** `file:line` — description and recommended fix

### Warnings
- ...

## Performance
### Critical
- ...

### Warnings
- ...

## Code Quality
### Issues
- ...

### Suggestions
- ...

## Action Items

| Priority | Issue | File | Action |
|----------|-------|------|--------|
| High | ... | ... | ... |
| Medium | ... | ... | ... |
| Low | ... | ... | ... |
EOF

# ── /brainstorm skill ────────────────────────────────────────────────────────
cat > "$PROJ_NAME/.claude/commands/brainstorm.md" << 'EOF'
Brainstorm this project and produce a detailed implementation plan.

Steps:
1. Read CLAUDE.md to understand the project name and goal.
2. Think about the problem space: who uses this, what problems it solves, what makes it valuable.
3. Generate 8-10 feature ideas, each with:
   - Feature name
   - User value (why it matters)
   - Complexity estimate (Low / Medium / High)
   - Priority score (1–10)
4. Propose 3 implementation approaches, each with:
   - Name and summary
   - Key technical decisions
   - Pros and cons
   - Best suited for: [scenario]
5. Select and justify the recommended approach.
6. Create a phased plan (3–4 phases) with concrete milestones.
7. Write everything to BRAINSTORM.md using the format below.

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
**Summary**: ...
**Key decisions**: ...
**Pros**: ...
**Cons**: ...
**Best for**: ...

### Approach B: [Name]
...

### Approach C: [Name]
...

## Recommended Approach
**[Name]** — [2–3 sentences of reasoning]

## Implementation Plan

### Phase 1: Foundation
- [ ] ...
**Milestone**: [what's working at end of phase]

### Phase 2: Core Features
...

### Phase 3: Polish & Testing
...

### Phase 4: Launch Prep
...
EOF

# ── Copy run-team.sh into the project ───────────────────────────────────────
if [[ -f "$SCRIPT_DIR/run-team.sh" ]]; then
  cp "$SCRIPT_DIR/run-team.sh" "$PROJ_NAME/run-team.sh"
  chmod +x "$PROJ_NAME/run-team.sh"
else
  printf "Warning: run-team.sh not found in %s — skipping copy.\n" "$SCRIPT_DIR" >&2
fi

# ── Done ─────────────────────────────────────────────────────────────────────
printf "Project '%s' created successfully!\n\n" "$PROJ_NAME"
printf "Next steps:\n"
printf "  cd %s\n" "$PROJ_NAME"
printf "  ./run-team.sh           # Start the multi-agent team\n"
printf "  claude                  # Or open an interactive session\n"
printf "\nAvailable skills:\n"
printf "  /brainstorm             # Generate ideas and implementation plan\n"
printf "  /gstack                 # Tech stack recommendations\n"
printf "  /review                 # Multi-perspective code review\n"
