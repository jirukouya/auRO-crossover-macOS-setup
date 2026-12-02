# Verify-Only, Repair, Rollback, and Uninstall

Load this reference only when the user asks to verify an existing install, repair launchers, roll back a DLL/overlay change, or uninstall uaRO.

## Verify-only existing installation

Do not create a bottle, patch `setup.exe`, import an artifact, run `deploy-app`, build an overlay, or rebuild launchers:

```zsh
scripts/uaro-crossover.zsh preflight --bottle "$BOTTLE_NAME" --allow-missing-installer --json
scripts/uaro-crossover.zsh bottle status --bottle "$BOTTLE_NAME"
scripts/uaro-crossover.zsh verify-registration --bottle "$BOTTLE_NAME" --applications-dir /Applications --json
scripts/uaro-crossover.zsh verify-live-runtime --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR" --json
```

If the user reports a specific error string (such as `Gepard::T Code: 3::110::12`), run:

```zsh
scripts/uaro-crossover.zsh diagnose --bottle "$BOTTLE_NAME" --error "$ERROR_TEXT" --json
```

## Repair (diagnostic by default)

Audits generated launcher bundles (shell syntax, `Info.plist`, bundled patch helper/profile, code signature). Does **not** patch the game, rebuild an overlay, rerun the raw-input probe, or repair Gecko:

```zsh
scripts/uaro-crossover.zsh repair --bottle "$BOTTLE_NAME"
```

Only run `--fix` after user confirmation that scope is limited to generated launchers:

```zsh
scripts/uaro-crossover.zsh repair --bottle "$BOTTLE_NAME" --fix
```

For other scopes, run the owning command directly (`patch-setup`, `check-gecko`, `configure`, or `overlay verify` + after-probe).

## Rollback

- **Option A rollback** (stop Wine first):
  ```zsh
  mv "$CX_ROOT/lib/wine/x86_64-windows/wow64win.dll.orig" "$CX_ROOT/lib/wine/x86_64-windows/wow64win.dll"
  ```
  Do not claim unpatched stock is safe if the stock probe was previously `AFFECTED=yes`.
- **Option B rollback**: remove or move only the named per-bottle overlay after preserving its manifest and state evidence. Never delete `CrossOver.app` or unrelated bottles.

## Uninstall

Confirm exact scope and target path before running:

```zsh
# Remove game directory + generated launchers (keeps bottle and CrossOver):
scripts/uaro-crossover.zsh uninstall --level game --bottle "$BOTTLE_NAME" --game-dir "$GAME_DIR" --confirm

# Remove the entire private bottle (keeps CrossOver and unrelated bottles):
scripts/uaro-crossover.zsh uninstall --level bottle --bottle "$BOTTLE_NAME" --confirm
```
