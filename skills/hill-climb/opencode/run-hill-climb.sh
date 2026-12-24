#!/bin/sh
# Launcher for the bi-daily OpenCode hill-climb (learning extraction).
# Deployed to ~/.config/opencode/self-improve/run-hill-climb.sh and invoked by an
# OpenCode automation (shell action, cron "0 20 */2 * *"). It returns at once and
# runs the job in a detached worker so the automation's shell timeout never cuts
# the model run short.
#
# All runs happen in one persistent, visible session (the automation's anchor
# session, renamed "self-improve hill-climb"). Change the model on that session
# in OpenCode and the next run uses it: the launcher never passes a model
# override, so the session's selected model wins (the hidden hill-climb agent's
# model is only the fallback while the session has none selected).
#
# Older disposable per-run sessions (titled "<hill-climb-run> <stamp>") are
# archived; any still archived after 24 hours are exported to logs/ and deleted.
# Logs and exported transcripts of the newest $KEEP_LOGS runs are kept.
#
# __AUTOMATION_ID__ and __SESSION_ID__ are replaced with the real ids at deploy time.
# `opencode_learning_extractor.py check-deployment` verifies the literal flags below.
set -eu

SELF="/Users/sala/.config/opencode/self-improve"
RUNNER="/Users/sala/.config/opencode/self-improve/opencode_learning_extractor.py"
PROMPT="/Users/sala/.config/opencode/self-improve/learning-extraction-v1.md"
SESSION_ID="__SESSION_ID__"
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

MESSAGE_TEMPLATE=$(cat <<'EOF'
<hill-climb-run>
Execute the OpenCode learning extraction defined in /Users/sala/.config/opencode/self-improve/learning-extraction-v1.md. Read that file in full first, then follow it exactly.

Use `python3 /Users/sala/.config/opencode/self-improve/opencode_learning_extractor.py` (this exact absolute path) for all database access, checkpoint changes, backups, validation, recovery, and live-memory writes. Run `prepare` first with these flags: --automation-id __AUTOMATION_ID__ --model-id __MODEL_ID__ --prompt-file /Users/sala/.config/opencode/self-improve/learning-extraction-v1.md

After `prepare`, file tools are explicitly allowed inside the printed run directory to read manifest.json, normalized_sessions.jsonl, and staged memory; write decisions.jsonl and session_dispositions.jsonl; and edit only files under staging/. Use the read/write/edit tools for files; shell is only for the runner. Never edit runner-generated metadata or anything under /Users/sala/.config/opencode/self-improve/extraction-control/. Then run `validate` and `commit`.

Never edit /Users/sala/.config/opencode/AGENTS.md, /Users/sala/.config/opencode/docs/**, /Users/sala/.config/opencode/AGENTS.extraction-log.md, or /Users/sala/.config/opencode/self-improve/watermark.json directly, and never advance the watermark by hand. If `prepare` reports an incomplete prior commit, run `recover --run-id <id>` for it first. If `prepare`, `recover`, or `unlock-abandoned` refuses, STOP and report the error verbatim; never invoke `repair-recover`. If `prepare` reports session_count 0, write an empty session_dispositions.jsonl, stage an empty-run ledger note, and `commit`. Finish with the Step 9 summary.
</hill-climb-run>
EOF
)

# Model currently selected on the persistent session (fallback: agent default).
session_model_id() {
  "$OC" api get "/api/session/$SESSION_ID" 2>/dev/null | /usr/bin/python3 -c '
import json, sys
try:
    session = json.load(sys.stdin).get("data") or {}
    model = session.get("model") or {}
    print(model.get("id") or "agent-default")
except Exception:
    print("agent-default")
'
}

# Delete archived disposable run sessions older than 24 hours.
cleanup_old_run_sessions() {
  "$OC" api get "/api/session?archived=true&limit=200" 2>/dev/null | /usr/bin/python3 -c '
import json, os, subprocess, sys, time
oc, keep_session, self_dir = sys.argv[1], sys.argv[2], sys.argv[3]
cutoff = int(time.time() * 1000) - 24 * 3600 * 1000
try:
    rows = json.load(sys.stdin).get("data", [])
except Exception:
    rows = []
for session in rows:
    sid = session.get("id")
    title = session.get("title") or ""
    if not sid or sid == keep_session or not title.startswith("<hill-climb-run> "):
        continue
    updated = (session.get("time") or {}).get("updated") or 0
    if not updated or updated >= cutoff:
        continue
    export = os.path.join(self_dir, "logs", "hill-climb-old-" + sid + ".session.json")
    try:
        with open(export, "wb") as fh:
            subprocess.run([oc, "session", "export", sid], stdout=fh, stderr=subprocess.DEVNULL, check=True)
        if os.path.getsize(export) == 0:
            os.remove(export)
            continue
    except Exception:
        try:
            os.remove(export)
        except OSError:
            pass
        continue
    if subprocess.run([oc, "session", "delete", sid], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
        print("hill-climb: retired archived session", sid, "transcript", export)
' "$OC" "$SESSION_ID" "$SELF"
}

worker() {
  echo "hill-climb: run $STAMP started $(date)"
  MODEL_ID="$(session_model_id)"
  echo "hill-climb: session $SESSION_ID model $MODEL_ID"
  MESSAGE=$(printf '%s' "$MESSAGE_TEMPLATE" | sed "s|__MODEL_ID__|$MODEL_ID|")

  status=0
  "$OC" run --session "$SESSION_ID" --agent hill-climb --auto "$MESSAGE" || status=$?
  echo "hill-climb: run exited $status at $(date)"

  cleanup_old_run_sessions

  # Retention: newest $KEEP_LOGS runs' logs (and their transcript exports).
  ls -1t "$SELF"/logs/hill-climb-*.log 2>/dev/null | tail -n +$((KEEP_LOGS + 1)) | while read -r old; do
    rm -f "$old" "${old%.log}.session.json"
  done
}

cd "$SELF"
worker >"$LOG" 2>&1 </dev/null &
echo "hill-climb: started worker pid $! log $LOG"
