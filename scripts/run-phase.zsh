#!/bin/zsh

set -euo pipefail
SCRIPT_DIR="${0:A:h}"
source "$SCRIPT_DIR/lib/crossover-common.zsh"

UARO_CLI="${UARO_CLI_BIN:-$SCRIPT_DIR/uaro-crossover.zsh}"
STATE_FILE="$(uo_state_file)"
LOG_DIR="${UARO_PHASE_LOG_DIR:-${STATE_FILE:h}/logs}"

PHASE="${1:-help}"
if (( $# )); then
  shift
fi

BOTTLE_NAME="uaro-crossover"
INSTALLER_ZIP=""
INSTALLER_DIR=""
RAWINPUT_SOURCE_DIR=""
CACHE_DIR="$HOME/Games/UaRO-CrossOver-artifacts"
GAME_DIR=""
ARTIFACT_DIR=""
APPLICATIONS_DIR=""
ROUTE=""
WIDTH="2560"
HEIGHT="1600"
NO_RUN_INSTALLER=0
CONFIGURE_KEYBOARD=0
CONFIRM_APP_CHANGE=0
LAUNCH_PATCHER=0
JSON_OUTPUT=0

usage() {
  cat <<'EOF'
Usage:
  run-phase.zsh prepare --bottle NAME (--installer-zip ZIP | --installer-dir DIR)
                        [--rawinput-source-dir DIR] [--cache-dir DIR]
                        [--no-run-installer] [--json]
  run-phase.zsh configure --bottle NAME [--game-dir DIR] [--artifact-dir DIR]
                          [--width N] [--height N] [--configure-keyboard] [--json]
  run-phase.zsh finalize --bottle NAME --route <stock|option-a|option-b>
                         [--game-dir DIR] [--artifact-dir DIR] [--applications-dir DIR]
                         [--confirm-app-change] [--launch-patcher] [--json]
EOF
}

if [[ "$PHASE" == "help" || "$PHASE" == "-h" || "$PHASE" == "--help" ]]; then
  usage
  exit 0
fi

while (( $# )); do
  case "$1" in
    --bottle) BOTTLE_NAME="$2"; shift 2 ;;
    --installer-zip) INSTALLER_ZIP="$2"; shift 2 ;;
    --installer-dir) INSTALLER_DIR="$2"; shift 2 ;;
    --rawinput-source-dir) RAWINPUT_SOURCE_DIR="$2"; shift 2 ;;
    --cache-dir) CACHE_DIR="$2"; shift 2 ;;
    --game-dir) GAME_DIR="$2"; shift 2 ;;
    --artifact-dir) ARTIFACT_DIR="$2"; shift 2 ;;
    --applications-dir) APPLICATIONS_DIR="$2"; shift 2 ;;
    --route) ROUTE="$2"; shift 2 ;;
    --width) WIDTH="$2"; shift 2 ;;
    --height) HEIGHT="$2"; shift 2 ;;
    --no-run-installer) NO_RUN_INSTALLER=1; shift ;;
    --configure-keyboard) CONFIGURE_KEYBOARD=1; shift ;;
    --confirm-app-change) CONFIRM_APP_CHANGE=1; shift ;;
    --launch-patcher) LAUNCH_PATCHER=1; shift ;;
    --json) JSON_OUTPUT=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) print -u2 -- "ERROR: unknown option: $1"; usage >&2; exit 2 ;;
  esac
done

uo_validate_bottle_name "$BOTTLE_NAME"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/phase-${PHASE}.log"
: > "$LOG_FILE"

typeset -a COMPLETED_STEPS=()
LAST_STEP_OUT=""

state_read_field() {
  local field_path="$1"
  python3 - "$STATE_FILE" "$field_path" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
field = sys.argv[2]
if not path.is_file():
    sys.exit(0)
try:
    data = json.loads(path.read_text(encoding="utf-8"))
except (OSError, json.JSONDecodeError):
    sys.exit(0)
cur = data
for part in field.split("."):
    if isinstance(cur, dict) and part in cur:
        cur = cur[part]
    else:
        sys.exit(0)
if cur is None:
    sys.exit(0)
if isinstance(cur, (dict, list)):
    print(json.dumps(cur, ensure_ascii=False))
else:
    print(cur)
PY
}

emit_result() {
  local result_status="$1"
  local next_action="$2"
  local failed_step="$3"
  local exit_code="$4"
  local message="$5"
  local extra_json="${6:-}"
  local steps_csv="${(j:,:)COMPLETED_STEPS}"

  python3 - "$PHASE" "$BOTTLE_NAME" "$result_status" "$next_action" "$failed_step" "$exit_code" "$message" "$LOG_FILE" "$steps_csv" "$extra_json" "$JSON_OUTPUT" <<'PY'
import json
import sys
from pathlib import Path

(
    phase,
    bottle,
    status,
    next_action,
    failed_step,
    exit_code_raw,
    message,
    log_file,
    steps_csv,
    extra_raw,
    json_flag,
) = sys.argv[1:]

payload = {
    "phase": phase,
    "bottle": bottle,
    "status": status,
    "completed_steps": [s for s in steps_csv.split(",") if s],
    "next_action": next_action,
    "log_path": log_file,
}
if message:
    payload["message"] = message
if failed_step:
    payload["failed_step"] = failed_step
    payload["exit_code"] = int(exit_code_raw)
    log_path = Path(log_file)
    if log_path.is_file():
        lines = log_path.read_text(encoding="utf-8", errors="replace").splitlines()
        payload["tail_lines"] = lines[-20:]
try:
    extra = json.loads(extra_raw)
    if isinstance(extra, dict):
        for key, value in extra.items():
            if value != "" and value is not None:
                payload[key] = value
except json.JSONDecodeError:
    pass

if json_flag == "1":
    print(json.dumps(payload, ensure_ascii=False, indent=2))
else:
    print(f"PHASE {phase}: {status.upper()}")
    if message:
        print(f"Message: {message}")
    if failed_step:
        print(f"Failed step: {failed_step} (exit {exit_code_raw})")
    print(f"Next action: {next_action}")
    print(f"Log: {log_file}")
PY
}

run_step() {
  local step_name="$1"
  shift
  local tmp_out
  tmp_out="$(mktemp "${TMPDIR:-/tmp}/uaro-step.XXXXXX")"
  print -r -- "=== STEP: $step_name ===" >> "$LOG_FILE"
  local rc=0
  set +e
  "$@" > "$tmp_out" 2>&1
  rc=$?
  set -e
  cat "$tmp_out" >> "$LOG_FILE"
  LAST_STEP_OUT="$(cat "$tmp_out")"
  rm -f "$tmp_out"
  if (( rc == 0 )); then
    COMPLETED_STEPS+=("$step_name")
  fi
  return $rc
}

fail_step() {
  local step_name="$1"
  local rc="$2"
  local message="$3"
  local extra_json="${4:-}"
  emit_result "blocked" "inspect_log_or_troubleshoot" "$step_name" "$rc" "$message" "$extra_json"
  exit "$rc"
}

resolve_artifact_dir() {
  if [[ -n "$ARTIFACT_DIR" ]]; then
    print -r -- "$ARTIFACT_DIR"
    return 0
  fi
  local from_state
  from_state="$(state_read_field "raw_input.artifact_dir")"
  if [[ -z "$from_state" ]]; then
    from_state="$(state_read_field "artifact_dir")"
  fi
  if [[ -n "$from_state" ]]; then
    print -r -- "$from_state"
    return 0
  fi
  local cx_build
  cx_build="$(state_read_field "crossover_build")"
  if [[ -n "$cx_build" && -d "$CACHE_DIR/crossover-$cx_build" ]]; then
    print -r -- "$CACHE_DIR/crossover-$cx_build"
    return 0
  fi
  return 1
}

run_prepare() {
  if [[ -n "$INSTALLER_ZIP" && -n "$INSTALLER_DIR" ]]; then
    fail_step "args" 2 "--installer-zip and --installer-dir are mutually exclusive"
  fi
  if [[ -z "$INSTALLER_ZIP" && -z "$INSTALLER_DIR" ]]; then
    fail_step "args" 2 "one of --installer-zip or --installer-dir is required"
  fi

  local -a installer_flag=()
  if [[ -n "$INSTALLER_ZIP" ]]; then
    installer_flag=(--installer-zip "$INSTALLER_ZIP")
  else
    installer_flag=(--installer-dir "$INSTALLER_DIR")
  fi

  run_step "preflight" "$UARO_CLI" preflight --bottle "$BOTTLE_NAME" "${installer_flag[@]}" --json || \
    fail_step "preflight" $? "preflight failed"

  local cx_build cx_version
  cx_build="$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d.get("crossover_build") or d.get("crossover",{}).get("build",""))' "$LAST_STEP_OUT" 2>/dev/null || true)"
  cx_version="$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d.get("crossover_version") or d.get("crossover",{}).get("version",""))' "$LAST_STEP_OUT" 2>/dev/null || true)"
  [[ -n "$cx_build" ]] || cx_build="$(state_read_field "crossover_build")"
  [[ -n "$cx_version" ]] || cx_version="$(state_read_field "crossover_version")"
  [[ -n "$cx_build" ]] || fail_step "preflight" 1 "unable to determine CrossOver build from preflight or state"

  if [[ -n "$RAWINPUT_SOURCE_DIR" ]]; then
    run_step "artifact-import" "$UARO_CLI" artifact import \
      --source-dir "$RAWINPUT_SOURCE_DIR" \
      --cache-dir "$CACHE_DIR" \
      --crossover-build "$cx_build" || \
      fail_step "artifact-import" $? "artifact import failed"
  else
    local -a fetch_cmd=("$UARO_CLI" artifact fetch --cache-dir "$CACHE_DIR" --crossover-build "$cx_build")
    if [[ -n "$cx_version" ]]; then
      fetch_cmd+=(--crossover-public-version "$cx_version")
    fi
    run_step "artifact-fetch" "${fetch_cmd[@]}" || \
      fail_step "artifact-fetch" $? "artifact fetch failed"
  fi

  local resolved_artifact
  resolved_artifact="$(resolve_artifact_dir || true)"
  [[ -n "$resolved_artifact" ]] || resolved_artifact="$CACHE_DIR/crossover-$cx_build"

  run_step "bottle-create" "$UARO_CLI" bottle create --bottle "$BOTTLE_NAME" || \
    fail_step "bottle-create" $? "bottle creation failed"

  local extra_json
  extra_json="$(python3 -c 'import json,sys; print(json.dumps({"crossover_build":sys.argv[1],"crossover_version":sys.argv[2],"artifact_dir":sys.argv[3]}))' "$cx_build" "$cx_version" "$resolved_artifact")"

  if (( NO_RUN_INSTALLER )); then
    emit_result "ok" "run_installer_gui" "" 0 "Prepare complete (installer launch skipped via --no-run-installer)." "$extra_json"
    return 0
  fi

  run_step "install" "$UARO_CLI" install --bottle "$BOTTLE_NAME" "${installer_flag[@]}" || \
    fail_step "install" $? "installer staging or launch failed" "$extra_json"

  emit_result "waiting_for_user" "complete_installer_gui_and_confirm_game_dir" "" 0 \
    "Installer launched. Finish the GUI wizard, confirm the installed game directory, then run phase-configure." \
    "$extra_json"
}

run_configure() {
  if [[ -z "$GAME_DIR" ]]; then
    GAME_DIR="$(state_read_field "game_dir")"
  fi
  [[ -n "$GAME_DIR" ]] || fail_step "args" 2 "--game-dir is required when not recorded in state.json"
  [[ -d "$GAME_DIR" ]] || fail_step "args" 1 "game directory does not exist: $GAME_DIR"

  local setup_exe
  setup_exe="$(find "$GAME_DIR" -maxdepth 2 -type f -iname 'setup.exe' -print -quit 2>/dev/null || true)"
  [[ -n "$setup_exe" ]] || fail_step "locate-setup" 1 "setup.exe was not found in $GAME_DIR"

  run_step "verify-registration" "$UARO_CLI" verify-registration --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR" --repair --json || \
    fail_step "verify-registration" $? "CrossOver bottle registration check failed"

  run_step "patch-setup" "$UARO_CLI" patch-setup --setup "$setup_exe" || \
    fail_step "patch-setup" $? "setup.exe compatibility patch failed"

  run_step "configure" "$UARO_CLI" configure \
    --game-dir "$GAME_DIR" \
    --width "$WIDTH" \
    --height "$HEIGHT" \
    --state-file "$STATE_FILE" || \
    fail_step "configure" $? "game configuration failed"

  if (( CONFIGURE_KEYBOARD )); then
    run_step "configure-keyboard" "$UARO_CLI" configure-keyboard --bottle "$BOTTLE_NAME" || \
      fail_step "configure-keyboard" $? "keyboard configuration failed"
  fi

  local gecko_status="pass"
  local gecko_rc=0
  run_step "check-gecko" "$UARO_CLI" check-gecko --bottle "$BOTTLE_NAME" --json || gecko_rc=$?
  if (( gecko_rc != 0 )); then
    local gecko_payload gecko_marker
    gecko_payload="$(state_read_field "gecko.payload")"
    gecko_marker="$(state_read_field "gecko.bottle_marker")"
    if [[ "$gecko_payload" == "pass" && "$gecko_marker" == "missing" ]]; then
      gecko_status="deferred_until_patcher"
      COMPLETED_STEPS+=("check-gecko:deferred")
    else
      fail_step "check-gecko" "$gecko_rc" "CrossOver Gecko payload is missing; install Gecko through CrossOver first"
    fi
  fi

  local resolved_artifact
  resolved_artifact="$(resolve_artifact_dir || true)"
  [[ -n "$resolved_artifact" ]] || fail_step "stock-probe" 1 "artifact directory is unknown; pass --artifact-dir or run phase-prepare first"

  run_step "stock-probe" "$UARO_CLI" overlay probe \
    --bottle "$BOTTLE_NAME" \
    --artifact-dir "$resolved_artifact" \
    --probe-scope before || \
    fail_step "stock-probe" $? "stock raw-input probe failed"

  local affected clobbered
  affected="$(state_read_field "overlay_probe_before_affected")"
  clobbered="$(state_read_field "overlay_probe_before_clobbered")"

  local phase_status recommended_route next_action msg
  if [[ "$affected" == "no" && "$clobbered" == "0" ]]; then
    phase_status="ok"
    recommended_route="stock"
    next_action="run_phase_finalize_stock"
    msg="Stock baseline is clean (AFFECTED=no, clobbered=0). Proceed with phase-finalize --route stock."
  elif [[ "$affected" == "yes" ]]; then
    phase_status="needs_runtime_choice"
    recommended_route="option-a"
    next_action="confirm_option_a_or_option_b"
    msg="Stock baseline is affected (AFFECTED=yes, clobbered=${clobbered:-unknown}). Ask user to confirm Option A (--confirm-app-change) or choose Option B."
  else
    fail_step "stock-probe" 1 "stock probe completed without a clear affected/clobbered verdict in state"
  fi

  local extra_json
  extra_json="$(python3 -c 'import json,sys; print(json.dumps({"game_dir":sys.argv[1],"artifact_dir":sys.argv[2],"gecko_status":sys.argv[3],"affected":sys.argv[4],"clobbered":sys.argv[5],"recommended_route":sys.argv[6]}))' \
    "$GAME_DIR" "$resolved_artifact" "$gecko_status" "$affected" "$clobbered" "$recommended_route")"

  emit_result "$phase_status" "$next_action" "" 0 "$msg" "$extra_json"
}

run_finalize() {
  case "$ROUTE" in
    stock|option-a|option-b) ;;
    *) fail_step "args" 2 "--route must be one of: stock, option-a, option-b" ;;
  esac

  if [[ -z "$GAME_DIR" ]]; then
    GAME_DIR="$(state_read_field "game_dir")"
  fi
  [[ -n "$GAME_DIR" ]] || fail_step "args" 2 "--game-dir is required when not recorded in state.json"

  local resolved_artifact=""
  if [[ "$ROUTE" == "option-a" || "$ROUTE" == "option-b" ]]; then
    resolved_artifact="$(resolve_artifact_dir || true)"
    [[ -n "$resolved_artifact" ]] || fail_step "args" 1 "artifact directory is required for route $ROUTE"
  fi

  if [[ "$ROUTE" == "option-a" ]]; then
    if (( ! CONFIRM_APP_CHANGE )); then
      fail_step "confirm-gate" 2 "Option A modifies shared CrossOver.app and requires explicit --confirm-app-change after user approval"
    fi
    run_step "deploy-app" "$UARO_CLI" deploy-app \
      --artifact-dir "$resolved_artifact" \
      --bottle "$BOTTLE_NAME" \
      --confirm-app-change || \
      fail_step "deploy-app" $? "Option A deploy-app failed"
    run_step "after-probe" "$UARO_CLI" overlay probe \
      --bottle "$BOTTLE_NAME" \
      --artifact-dir "$resolved_artifact" \
      --probe-scope after || \
      fail_step "after-probe" $? "Option A after-probe failed"
  elif [[ "$ROUTE" == "option-b" ]]; then
    local cx_build
    cx_build="$(state_read_field "crossover_build")"
    [[ -n "$cx_build" ]] || fail_step "overlay-build" 1 "crossover_build missing in state.json"
    run_step "overlay-build" "$UARO_CLI" overlay build \
      --bottle "$BOTTLE_NAME" \
      --artifact-dir "$resolved_artifact" || \
      fail_step "overlay-build" $? "Option B overlay build failed"
    run_step "artifact-verify-overlay" "$UARO_CLI" artifact verify \
      --artifact-dir "$resolved_artifact" \
      --crossover-build "$cx_build" \
      --mode overlay || \
      fail_step "artifact-verify-overlay" $? "Option B artifact verification failed"
    run_step "overlay-verify" "$UARO_CLI" overlay verify \
      --bottle "$BOTTLE_NAME" \
      --artifact-dir "$resolved_artifact" || \
      fail_step "overlay-verify" $? "Option B overlay verify failed"
  else
    local affected clobbered
    affected="$(state_read_field "overlay_probe_before_affected")"
    clobbered="$(state_read_field "overlay_probe_before_clobbered")"
    if [[ "$affected" != "no" || "$clobbered" != "0" ]]; then
      fail_step "stock-gate" 1 "route stock requires clean stock probe (AFFECTED=no, clobbered=0); got affected=${affected:-missing}, clobbered=${clobbered:-missing}"
    fi
    COMPLETED_STEPS+=("stock-gate")
  fi

  local -a launcher_cmd=("$UARO_CLI" build-launchers --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR" --replace)
  local -a reg_cmd=("$UARO_CLI" verify-registration --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR" --json)
  if [[ -n "$APPLICATIONS_DIR" ]]; then
    launcher_cmd+=(--applications-dir "$APPLICATIONS_DIR")
    reg_cmd+=(--applications-dir "$APPLICATIONS_DIR")
  fi

  run_step "build-launchers" "${launcher_cmd[@]}" || \
    fail_step "build-launchers" $? "launcher generation failed"

  run_step "verify-registration" "${reg_cmd[@]}" || \
    fail_step "verify-registration" $? "post-launcher registration verification failed"

  if (( LAUNCH_PATCHER )); then
    run_step "launch-patcher" "$UARO_CLI" launch-patcher --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR" || \
      fail_step "launch-patcher" $? "launch-patcher failed"
  fi

  local extra_json
  extra_json="$(python3 -c 'import json,sys; print(json.dumps({"route":sys.argv[1],"game_dir":sys.argv[2],"registration":"pass","patcher_launched":sys.argv[3]=="1"}))' \
    "$ROUTE" "$GAME_DIR" "$LAUNCH_PATCHER")"

  emit_result "ok" "show_opensetup_sop_then_user_login_and_verify_live_runtime" "" 0 \
    "Finalize complete for route ${ROUTE}. Show OpenSetup SOP, let user log in and enter a map, then run verify-live-runtime." \
    "$extra_json"
}

case "$PHASE" in
  prepare) run_prepare ;;
  configure) run_configure ;;
  finalize) run_finalize ;;
  *) print -u2 -- "ERROR: unknown phase: $PHASE"; usage >&2; exit 2 ;;
esac
