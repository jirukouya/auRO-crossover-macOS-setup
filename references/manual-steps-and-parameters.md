# Manual Atomic Steps, Parameters, and Reporting Appendix

Use this reference only when a `phase-*` batch command fails, when resuming a single step manually, or when auditing individual command flags. Normal installations should run `phase-prepare`, `phase-configure`, and `phase-finalize` from `SKILL.md`.

## Variable Ledger (from `preflight --json`)

| Ledger value | Pre-flight JSON key | Status rule |
|---|---|---|
| `CROSSOVER_APP` | `crossover_app` | PASS only when the path exists and belongs to the resolved build |
| `CX_VERSION` | `crossover_version` | PASS when read from the current app |
| `CX_BUILD` | `crossover_build` | PASS only when it matches the supported build (`26.3.0.*`) or a matching artifact is verified |
| `BOTTLE_NAME` | `bottle` | PASS after user choice or unambiguous existing-state match (default `uaro-crossover`) |
| `BOTTLE_PATH` | `bottle_dir` | PASS when the returned path exists; absent is expected before fresh bottle creation |
| `INSTALLER_SOURCE` | `installer_source` | PASS only when installer status is complete |
| `INSTALLER_TYPE` | `installer_type` | `zip` maps to `--installer-zip`; `directory` maps to `--installer-dir`; never set both |
| `RAWINPUT_SOURCE_DIR` | `rawinput_source_dir` | PASS only when the fetched or manually supplied source report is valid |
| `RAWINPUT_RELEASE` | `raw_input.release` | PASS only when the exact Release asset, archive digest, and inner `SHA256SUMS` pass |

State file: `STATE_FILE="$HOME/Library/Application Support/uaRO-CrossOver/state.json"`.

## Typical Durations (Apple Silicon, local SSD, ~4.6 GB installer)

- `preflight` ZIP verification: ~20–40s
- `artifact fetch`: ~3–10s
- `bottle create`: ~10–30s
- `install` staging large `.bin` parts: ~15–45s, then waits for user GUI completion (`WAITING_FOR_USER`)
- `patch-setup` + `configure` + `check-gecko` + stock `probe`: ~15–30s
- `deploy-app` + after-probe + `build-launchers` + `verify-registration`: ~15–30s

## Atomic Commands (Equivalent to the 3 Phase Batches)

### Phase A & B (`phase-prepare`)

```zsh
scripts/uaro-crossover.zsh preflight --bottle "$BOTTLE_NAME" --installer-zip "$INSTALLER_ZIP" --json
# Or existing bottle without installer:
scripts/uaro-crossover.zsh preflight --bottle "$BOTTLE_NAME" --allow-missing-installer --json

scripts/uaro-crossover.zsh artifact fetch \
  --cache-dir "$HOME/Games/UaRO-CrossOver-artifacts" \
  --crossover-build "$CX_BUILD" \
  --crossover-public-version "$CX_VERSION"
# Offline fallback only if the matching GitHub Release is unavailable:
scripts/uaro-crossover.zsh artifact import \
  --source-dir "$RAWINPUT_SOURCE_DIR" \
  --cache-dir "$HOME/Games/UaRO-CrossOver-artifacts" \
  --crossover-build "$CX_BUILD"

scripts/uaro-crossover.zsh bottle create --bottle "$BOTTLE_NAME"
scripts/uaro-crossover.zsh install --bottle "$BOTTLE_NAME" --installer-zip "$INSTALLER_ZIP"
```

### Phase C & D (`phase-configure`)

```zsh
scripts/uaro-crossover.zsh verify-registration --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR" --repair --json
scripts/uaro-crossover.zsh patch-setup --setup "$GAME_DIR/setup.exe"
scripts/uaro-crossover.zsh configure --game-dir "$GAME_DIR" --width 2560 --height 1600 --state-file "$STATE_FILE"
# Optional if user requested keyboard mapping:
scripts/uaro-crossover.zsh configure-keyboard --bottle "$BOTTLE_NAME"
scripts/uaro-crossover.zsh check-gecko --bottle "$BOTTLE_NAME" --json
scripts/uaro-crossover.zsh overlay probe --bottle "$BOTTLE_NAME" --artifact-dir "$ARTIFACT_DIR" --probe-scope before
```

`patch-setup` verifies three hash-locked sites before mutating bytes:
- Site A: `DC D8` → `D8 D8`
- Site B: `DC D0` → `D8 D0`
- Site C: `mss32.dll` → `mss32.off`

Stock probe interpretation:
- `AFFECTED=no` and `clobbered=0` → clean stock route (`--route stock`); do not deploy a DLL.
- `AFFECTED=yes` and `clobbered > 0` (e.g. `238`) → affected; default to Option A (`--route option-a --confirm-app-change`), or Option B (`--route option-b`) if user declines modifying `CrossOver.app`.

### Phase E (`phase-finalize`)

```zsh
# Option A (default after explicit user confirmation):
scripts/uaro-crossover.zsh deploy-app --artifact-dir "$ARTIFACT_DIR" --bottle "$BOTTLE_NAME" --confirm-app-change
scripts/uaro-crossover.zsh overlay probe --bottle "$BOTTLE_NAME" --artifact-dir "$ARTIFACT_DIR" --probe-scope after

# Option B (only if user refuses to modify CrossOver.app):
scripts/uaro-crossover.zsh overlay build --bottle "$BOTTLE_NAME" --artifact-dir "$ARTIFACT_DIR"
scripts/uaro-crossover.zsh artifact verify --artifact-dir "$ARTIFACT_DIR" --crossover-build "$CX_BUILD" --mode overlay
scripts/uaro-crossover.zsh overlay verify --bottle "$BOTTLE_NAME" --artifact-dir "$ARTIFACT_DIR"

# Launchers & registration gate:
scripts/uaro-crossover.zsh build-launchers --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR" --replace
scripts/uaro-crossover.zsh verify-registration --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR" --json
scripts/uaro-crossover.zsh launch-patcher --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR"
```

### Live Runtime Verification (after user logs in and enters a map)

```zsh
scripts/uaro-crossover.zsh verify-live-runtime --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR" --json
P=$(ps -axo pid=,comm=,args= | python3 scripts/find-uaro-process.py)
lsof -p "$P" | grep wow64win.dll
```

## Technical Appendix for Completion Report

Include only when requested or when troubleshooting:
1. Route used (fresh install / resume / verify / repair / uninstall) and runtime branch (`stock` / `option-a` / `option-b`).
2. Actual CrossOver app path, version, `CX_BUILD`, bottle, and `GAME_DIR`.
3. Artifact identity, installer status, and `setup.exe` patch status.
4. Stock probe (`AFFECTED`, `clobbered`) and after-probe / `deploy-app` SHA-256.
5. Registration (`cxmenu --query`, launcher paths under `/Applications` or `~/Applications`) and live-runtime result (`uaRO.exe` uptime >= 15s, `lsof` `wow64win.dll` path).
