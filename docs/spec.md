# Spec: Per-Member Team Greetings

## Goal

Give every OMP team member (ba, dev-be, dev-fe, devops, tester) its own greeting so each agent can introduce itself when it starts work.

Source request (CEO, verbatim): "hi team , all member should have your own greetings"

## Scope

### In

- Each of the 5 team members has a greeting: `ba`, `dev-be`, `dev-fe`, `devops`, `tester`.
- Greeting exists in the agent definition files under `.omp/agents/`.
- `script/setup-dev-team.ps1` stays the single source of truth for generated team files.

### Out

- New agents or roles.
- Changes to agent tools, blocking flags, or workflow steps in `.omp/commands/team.md`.
- Application code, backend, frontend, infrastructure. No API or database change.
- Greetings for non-team agents.

## User Stories

- As CEO, I want each team member to greet me in its own way, so I can tell who is speaking.
- As CEO, I want re-running `script/setup-dev-team.ps1` to produce the same team files, so setup stays reproducible.
- As Tech Lead (team command), I want the greeting rule to stay consistent across the team, so every member behaves the same way.

## Acceptance Criteria

- AC-1: All 5 team agents (`ba`, `dev-be`, `dev-fe`, `devops`, `tester`) have a greeting defined. (Exact form: see OQ-1.)
- AC-2: Each member's greeting is distinct from the other 4. (Whether distinctness is required: see OQ-2.)
- AC-3: Re-running `script/setup-dev-team.ps1` (with `-Force`) regenerates the same greeting content as the committed `.omp/agents/*.md` files.
- AC-4: Re-running the script without `-Force` on existing files skips them and changes nothing.
- AC-5: The greeting does not change agent name, description, tools, blocking, or workflow steps.
- AC-6: Greeting content uses the approved language. (See OQ-5.)

## API Contract (BE <= FE)

none

## Tasks

### dev-be

none (no backend, API, or database change).

### dev-fe

none (no UI change).

### devops

- Update `script/setup-dev-team.ps1` so each `Write-TeamFile` block contains the agreed greeting for that agent.
- Keep the script idempotent: `-Force` overwrites, default skips existing files.
- Do not change agent tools, blocking flags, or other script behavior.
- If `.omp/commands/team.md` needs a greeting rule (see OQ-4), add it in the script template and the live file.

## Open Questions

- OQ-1: What is a "greeting" concretely? Options: (a) a frontmatter field (e.g. `greeting:`), (b) a sentence in the agent `.md` prompt telling the agent to greet when it starts, (c) first-line output on the agent's first message, (d) a PowerShell reply in `setup-dev-team.ps1`. The repo has no greeting field today; frontmatter fields are `name`, `description`, `tools`, `blocking`. CEO to choose.
- OQ-2: Must the greetings be distinct per member? The word "own" suggests yes, but CEO to confirm.
- OQ-3: Should `script/setup-dev-team.ps1` be updated to generate the greetings? If the script is not updated, a re-run with `-Force` would erase hand-edited greetings. Recommend: yes, update script. CEO to confirm.
- OQ-4: Should `.omp/commands/team.md` require the Tech Lead to display or relay each member's greeting? CEO to confirm.
- OQ-5: What language? The request is English, but the team command says "Reply to the CEO in the language of the request." Greetings could be English or the CEO's preferred language. CEO to choose.
- OQ-6: Should greetings be casual or formal in tone? CEO to provide examples or confirm the BA can draft them for approval.
