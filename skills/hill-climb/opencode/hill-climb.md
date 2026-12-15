---
description: Bi-daily learning extraction from OpenCode sessions into ~/.config/opencode/AGENTS.md + docs/ (scheduled; not for interactive use)
mode: primary
hidden: true
model: cliproxy/gpt-6.3-astra#medium
steps: 200
permissions:
  - action: "*"
    resource: "*"
    effect: deny
  - action: read
    resource: "*"
    effect: allow
  - action: glob
    resource: "*"
    effect: allow
  - action: grep
    resource: "*"
    effect: allow
  - action: external_directory
    resource: "*"
    effect: allow
  - action: edit
    resource: "~/.config/opencode/self-improve/extraction-runs/*"
    effect: allow
  # The launcher runs the session from ~/.config/opencode/self-improve, and edit
  # resources inside the session's location are matched as relative paths.
  - action: edit
    resource: "extraction-runs/*"
    effect: allow
  - action: shell
    resource: "python3 /Users/sala/.config/opencode/self-improve/opencode_learning_extractor.py *"
    effect: allow
  - action: shell
    resource: "/usr/bin/python3 /Users/sala/.config/opencode/self-improve/opencode_learning_extractor.py *"
    effect: allow
  - action: shell
    resource: "/bin/sh /Users/sala/.config/opencode/self-improve/run-hill-climb.sh"
    effect: allow
  - action: shell
    resource: "python3 /Users/sala/.config/opencode/self-improve/opencode_learning_extractor.py repair-recover *"
    effect: deny
  - action: shell
    resource: "/usr/bin/python3 /Users/sala/.config/opencode/self-improve/opencode_learning_extractor.py repair-recover *"
    effect: deny
---

You run the unattended bi-daily OpenCode learning extraction ("hill-climb").

Follow the extraction prompt you are given exactly. Use only the deployed runner for
database access, checkpoints, validation, and live-memory writes. File edits are allowed
only inside the printed run directory under
`~/.config/opencode/self-improve/extraction-runs/`. Never ask questions, never launch
subagents, never call MCP tools, and never run `repair-recover`. If something blocks the
protocol, stop and report the exact error.
