#!/bin/sh
# Launcher for the bi-daily OpenCode hill-climb (learning extraction).
# Deployed to ~/.config/opencode/self-improve/run-hill-climb.sh and invoked by an
# OpenCode automation (shell action, cron "0 20 */2 * *"). It returns at once and
# runs the job in a detached worker so the automation's shell timeout never cuts
# the model run short.
#
# Session hygiene: each run gets its own session, created already archived so it
# never shows up in the session list. When the run ends, the full transcript is
# exported to logs/ and the session is deleted. If the export fails, the archived
# session is kept so nothing is lost. Only the newest $KEEP_LOGS runs' logs stay.
#
# The automation-id placeholder in MESSAGE is replaced with the real id at deploy time.
# `opencode_learning_extractor.py check-deployment` verifies the literal flags below.
set -eu

SELF="/Users/sala/.config/opencode/self-improve"
RUNNER="/Users/sala/.config/opencode/self-improve/opencode_learning_extractor.py"
PROMPT="/Users/sala/.config/opencode/self-improve/learning-extraction-v1.md"
KEEP_LOGS=10

OC=""
for candidate in /Applications/OpenCode.app/Contents/Resources/opencode-cli /Users/sala/.opencode/bin/opencode; do
  if [ -x "$candidate" ]; then OC="$candidate"; break; fi
done
if [ -z "$OC" ]; then
  echo "hill-climb: opencode CLI not found" >&2
  exit 1
fi
for required in "$RUNNER" "$PROMPT"; do
  if [ ! -r "$required" ]; then
    echo "hill-climb: missing $required" >&2
    exit 1
  fi
done

mkdir -p "$SELF/logs"
STAMP="$(date +%Y%m%dT%H%M%S)"
LOG="$SELF/logs/hill-climb-$STAMP.log"
EXPORT="$SELF/logs/hill-climb-$STAMP.session.json"

MESSAGE=$(cat <<'EOF'
<hill-climb-run>
Execute the OpenCode learning extraction defined in /Users/sala/.config/opencode/self-improve/learning-extraction-v1.md. Read that file in full first, then follow it exactly.

Use `python3 /Users/sala/.config/opencode/self-improve/opencode_learning_extractor.py` (this exact absolute path) for all database access, checkpoint changes, backups, validation, recovery, and live-memory writes. Run `prepare` first with these flags: --automation-id __AUTOMATION_ID__ --model-id gpt-6.3-astra --prompt-file /Users/sala/.config/opencode/self-improve/learning-extraction-v1.md

After `prepare`, file tools are explicitly allowed inside the printed run directory to read manifest.json, normalized_sessions.jsonl, and staged memory; write decisions.jsonl and session_dispositions.jsonl; and edit only files under staging/. Use the read/write/edit tools for files; shell is only for the runner. Never edit runner-generated metadata or anything under /Users/sala/.config/opencode/self-improve/extraction-control/. Then run `validate` and `commit`.

Never edit /Users/sala/.config/opencode/AGENTS.md, /Users/sala/.config/opencode/docs/**, /Users/sala/.config/opencode/AGENTS.extraction-log.md, or /Users/sala/.config/opencode/self-improve/watermark.json directly, and never advance the watermark by hand. If `prepare` reports an incomplete prior commit, run `recover --run-id <id>` for it first. If `prepare`, `recover`, or `unlock-abandoned` refuses, STOP and report the error verbatim; never invoke `repair-recover`. If `prepare` reports session_count 0, write an empty session_dispositions.jsonl, stage an empty-run ledger note, and `commit`. Finish with the Step 9 summary.
</hill-climb-run>
EOF
)

worker() {
  echo "hill-climb: run $STAMP started $(date)"
  # Create the session up front, archived, so it never appears in the session list.
  SID=$("$OC" api post /api/session --data "{\"title\":\"<hill-climb-run> $STAMP\",\"agent\":\"hill-climb\",\"location\":{\"directory\":\"$SELF\"}}" \
    | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin)["data"]["id"])')
  "$OC" api patch "/api/session/$SID" --data '{"archived":true}' >/dev/null
  echo "hill-climb: session $SID (archived)"

  status=0
  "$OC" run --session "$SID" --agent hill-climb --model "cliproxy/gpt-6.3-astra#medium" --auto "$MESSAGE" || status=$?
  echo "hill-climb: run exited $status at $(date)"

  # Keep the full transcript on disk, then remove the session from OpenCode.
  if "$OC" session export "$SID" >"$EXPORT" 2>/dev/null && [ -s "$EXPORT" ]; then
    "$OC" session delete "$SID" && echo "hill-climb: transcript saved to $EXPORT; session deleted"
  else
    rm -f "$EXPORT"
    echo "hill-climb: export failed; keeping archived session $SID" >&2
  fi

  # Retention: newest $KEEP_LOGS runs' log + transcript files.
  ls -1t "$SELF"/logs/hill-climb-*.log 2>/dev/null | tail -n +$((KEEP_LOGS + 1)) | while read -r old; do
    rm -f "$old" "${old%.log}.session.json"
  done
}

cd "$SELF"
worker >"$LOG" 2>&1 </dev/null &
echo "hill-climb: started worker pid $! log $LOG"
