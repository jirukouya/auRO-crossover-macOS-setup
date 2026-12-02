#!/bin/zsh

set -euo pipefail
SCRIPT_DIR="${0:A:h}"

usage() {
  print "Usage: uaro-crossover.zsh <phase-prepare|phase-configure|phase-finalize|preflight|continue|artifact|bottle|install|patch-setup|check-gecko|configure|configure-keyboard|deploy-app|overlay|build-launchers|verify-registration|launch-patcher|launch-setup|verify-live-runtime|diagnose|repair|uninstall> [options]"
  print ""
  print "CrossOver is the only supported runtime. Use --help on each command for details."
}

command="${1:-help}"
if (( $# )); then
  shift
fi

case "$command" in
  phase-prepare)
    exec "$SCRIPT_DIR/run-phase.zsh" prepare "$@"
    ;;
  phase-configure)
    exec "$SCRIPT_DIR/run-phase.zsh" configure "$@"
    ;;
  phase-finalize)
    exec "$SCRIPT_DIR/run-phase.zsh" finalize "$@"
    ;;
  preflight)
    exec "$SCRIPT_DIR/preflight.zsh" "$@"
    ;;
  continue)
    exec python3 "$SCRIPT_DIR/continue.py" "$@"
    ;;
  artifact)
    exec "$SCRIPT_DIR/artifact" "$@"
    ;;
  bottle)
    exec "$SCRIPT_DIR/bottle.zsh" "$@"
    ;;
  install)
    exec "$SCRIPT_DIR/stage-installer.zsh" --run "$@"
    ;;
  patch-setup)
    exec "$SCRIPT_DIR/patch-setup" "$@"
    ;;
  check-gecko)
    exec "$SCRIPT_DIR/check-gecko.zsh" "$@"
    ;;
  configure)
    exec python3 "$SCRIPT_DIR/configure-game.py" "$@"
    ;;
  configure-keyboard)
    exec "$SCRIPT_DIR/configure-keyboard.zsh" "$@"
    ;;
  overlay)
    exec "$SCRIPT_DIR/overlay.zsh" "$@"
    ;;
  deploy-app)
    exec "$SCRIPT_DIR/deploy-app.zsh" "$@"
    ;;
  build-launchers)
    exec "$SCRIPT_DIR/build-launchers.zsh" "$@"
    ;;
  verify-registration)
    exec zsh "$SCRIPT_DIR/verify-registration.zsh" "$@"
    ;;
  launch-patcher)
    exec "$SCRIPT_DIR/launch-patcher.zsh" "$@"
    ;;
  launch-setup)
    exec "$SCRIPT_DIR/launch-patcher.zsh" --setup "$@"
    ;;
  verify-live-runtime)
    exec "$SCRIPT_DIR/verify-live-runtime.zsh" "$@"
    ;;
  diagnose)
    exec "$SCRIPT_DIR/diagnose.zsh" "$@"
    ;;
  repair)
    exec "$SCRIPT_DIR/repair.zsh" "$@"
    ;;
  uninstall)
    exec "$SCRIPT_DIR/uninstall.zsh" "$@"
    ;;
  help|-h|--help)
    usage
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac
