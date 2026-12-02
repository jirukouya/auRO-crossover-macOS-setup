---
name: auro-crossover-macos-setup
version: 0.3.0-experimental
description: >-
  Install, repair, verify, or uninstall uaRO on Apple Silicon macOS using
  CrossOver. Trigger when this GitHub repo or SKILL.md is handed to a fresh
  AI session with "install uaRO", "uaRO CrossOver", Gepard T Code 3::110::12,
  or wow64win.dll, even if the user does not say "use a Skill." Read this file
  once and execute via the 3 phase batch commands; do not load references/
  unless blocked or explicitly needed. Do not use for Whisky-only installs.
compatibility: Apple Silicon macOS; CrossOver 26.3.0 line (public 26.3 / 26.3.0, build 26.3.0.*); requires zsh, Python 3, CrossOver, HTTPS access to the public GitHub Release API, the repository scripts/references, and a user-supplied uaRO installer.
---

# uaRO on macOS via CrossOver — Install Skill

Read this file once and run from the repository root (`scripts/uaro-crossover.zsh`). Normal installs use **3 batch phase commands** (`phase-prepare`, `phase-configure`, `phase-finalize`) that log full output to disk and emit compact JSON, stopping only at human gates.

## Fresh-session execution contract

1. **Repo & prerequisites**: If not already in this repo, clone `https://github.com/jirukouya/auRO-crossover-macOS-setup` and `cd` into it. Requirements: Apple Silicon Mac, CrossOver **26.3.0** (`CX_BUILD` matching `26.3.0.*`), user-supplied uaRO installer (`UaRO_Setup.exe`, `UaRO_Setup-1.bin`, `UaRO_Setup-2.bin` as ZIP or folder), and internet access for build-matched GitHub Release `artifact fetch` (validated via `SHA256SUMS` / `github_release_api`).
2. **Progressive disclosure**: Do **not** read `references/` up front. Only open the specific reference file when a phase returns `blocked`, when resuming manually, or when the user asks for repair/uninstall/AzzyAI.
3. **Locate installer once**: Search `~/Downloads`, `~/Documents`, `~/Games`, and `~/Desktop`. Run `ls -lO` on candidates — if flagged `dataless` (iCloud cloud-only), tell the user to right-click → Download Now. If not found, ask **once** for its path; never download or invent the uaRO installer.
4. **Defaults**: `BOTTLE_NAME=uaro-crossover`, `CACHE_DIR=$HOME/Games/UaRO-CrossOver-artifacts`. Never reuse paths from another machine.
5. **Hard safety gates**:
   - Option A (`deploy-app`) backs up `wow64win.dll.orig` and replaces `wow64win.dll` inside `CrossOver.app`; **never** pass `--confirm-app-change` without explicit user approval.
   - Option B builds a per-bottle overlay; never launch Option B through stock CrossOver wine.
   - Never run Whisky commands or create `Game.app` / resident daemons. Launchers go under `/Applications` (with `~/Applications` fallback).

## Route selection

- **Fresh install** → run Phases 1 → 2 → 3 below.
- **Resume / partial install ("继续安装")** → run read-only planner first:
  ```zsh
  scripts/uaro-crossover.zsh continue --bottle uaro-crossover --json
  ```
  Then resume at the corresponding phase (`phase-prepare`, `phase-configure`, or `phase-finalize`).
- **Verify-only existing installation** / **Repair** / **Rollback** / **Uninstall** → read [`references/repair-rollback-uninstall.md`](./references/repair-rollback-uninstall.md) (uses `preflight --allow-missing-installer`, `repair --bottle`, `verify-registration`, `verify-live-runtime`, `uninstall`).
- **Optional AzzyAI** (only when explicitly requested *after* core install passes) → read [`AZZYAI_FIXES.md`](./AZZYAI_FIXES.md). Never ask about AzzyAI during core install.

## Core 3-phase workflow

Explain progress to beginners in plain language (Install → Configure & Check → Create Launchers & Test). Keep logs and hashes out of normal replies unless blocked.

### Phase 1 — Prepare bottle, artifact, and launch installer

```zsh
scripts/uaro-crossover.zsh phase-prepare \
  --bottle uaro-crossover \
  --installer-zip "$INSTALLER_ZIP" \
  --json
# Use --installer-dir "$INSTALLER_DIR" instead if already extracted.
# Add --rawinput-source-dir "$DIR" only if the matching GitHub Release is unavailable.
```

Runs `preflight` → `artifact fetch` → `bottle create` → `install` (stages and launches `UaRO_Setup.exe`).

**Human Gate 1**: Stop when `status=waiting_for_user`. Tell the user to complete the uaRO installer GUI and confirm the installed `GAME_DIR` (the folder containing `uaRO.exe` and `setup.exe`).

### Phase 2 — Registration, patch, configure, Gecko, and stock probe

```zsh
scripts/uaro-crossover.zsh phase-configure \
  --bottle uaro-crossover \
  --game-dir "$GAME_DIR" \
  --json
# Optional: add --width W --height H (default 2560x1600) or --configure-keyboard.
```

Runs `verify-registration --repair` (verifies `cxmenu --query` / `CXMenuMacOSX`) → `patch-setup` (installed `setup.exe`, never `UaRO_Setup.exe`) → `configure` → `check-gecko` (if payload passes but bottle marker is missing, defers until Patcher launch) → stock `overlay probe --probe-scope before`.

**Human Gate 2** (branch on JSON `recommended_route` / `affected`):
- `affected=no`, `clobbered=0` → stock baseline is clean; proceed directly to Phase 3 with `--route stock`.
- `affected=yes` → **stop and ask the user** to approve **Option A** (default: backup & replace `wow64win.dll` inside `CrossOver.app`) or choose **Option B** (per-bottle overlay, ~870 MB, leaves `CrossOver.app` untouched).

### Phase 3 — Deploy fix, build launchers, verify registration, and launch

```zsh
# Option A (ONLY after user approves modifying CrossOver.app):
scripts/uaro-crossover.zsh phase-finalize \
  --bottle uaro-crossover \
  --game-dir "$GAME_DIR" \
  --route option-a \
  --confirm-app-change \
  --json

# Option B (if user declined Option A): --route option-b (no --confirm-app-change)
# Clean stock: --route stock
```

Runs `deploy-app` + `overlay probe --probe-scope after` (`overlay_probe_after`) for Option A, or `overlay build` + `verify` for Option B, then `build-launchers --replace` (signed on-demand Patcher & Settings apps under `/Applications`) and final `verify-registration`.

**Human Gate 3 — First-time Settings SOP & live play test**:
1. Open Settings (`scripts/uaro-crossover.zsh launch-setup --bottle uaro-crossover --game-dir "$GAME_DIR"`) and tell the user to set:
   - **Resolution**: `2560 x 1600` (or requested size)
   - **Graphics API**: **DirectX 9**
   - **Restrict mouse to window**: **unchecked** (ticked by default)
   Then click **OK** and close Settings. Do not open Settings and Patcher simultaneously.
2. Launch Patcher (`scripts/uaro-crossover.zsh launch-patcher --bottle uaro-crossover --game-dir "$GAME_DIR"`). If Gecko was deferred, complete the CrossOver Gecko prompt. Let the Patcher update, launch the client, log in, and enter a map.
3. Once in-game, run final live verification (and re-run `check-gecko` if it was deferred):
   ```zsh
   scripts/uaro-crossover.zsh verify-live-runtime --bottle uaro-crossover --game-dir "$GAME_DIR" --json
   ```

## Completion report

Lead with this plain-language summary before any technical details:

```text
现在能不能玩：PASS / 未完成 / 被阻断
CrossOver 是否能识别 uaRO：PASS / 未确认 / BLOCKED
Patcher/Settings 是否可用：PASS / 未生成 / 失败
```

Then list: what works now, what the user still needs to do (if anything), and any unconfirmed checks.

## On-demand references (read only when needed)

- [`references/manual-steps-and-parameters.md`](./references/manual-steps-and-parameters.md) — atomic commands, ledger schema, durations, full reporting appendix.
- [`references/repair-rollback-uninstall.md`](./references/repair-rollback-uninstall.md) — verify-only, `repair --fix`, Option A/B rollback, scoped uninstall.
- [`references/troubleshooting.md`](./references/troubleshooting.md) — `Gepard::T Code: 3::110::12`, Settings/Gecko failures, mismatch triage.
- [`references/runtime-routing.md`](./references/runtime-routing.md) & [`references/raw-input-fix.md`](./references/raw-input-fix.md) — deep runtime and raw-input rules.
- [`AZZYAI_FIXES.md`](./AZZYAI_FIXES.md) — separate optional AzzyAI add-on.
