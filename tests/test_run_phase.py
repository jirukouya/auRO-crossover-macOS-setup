#!/usr/bin/env python3
"""Unit tests for scripts/run-phase.zsh using a mock CLI binary."""

from __future__ import annotations

import json
import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLI = ROOT / "scripts" / "uaro-crossover.zsh"


MOCK_CLI_BODY = """#!/usr/bin/env python3
import json
import os
import sys
from pathlib import Path

log_file = Path(os.environ["MOCK_CALL_LOG"])
state_file = Path(os.environ["HOME"]) / "Library/Application Support/uaRO-CrossOver/state.json"
state_file.parent.mkdir(parents=True, exist_ok=True)
behavior = json.loads(os.environ.get("MOCK_BEHAVIOR", "{}"))

args = sys.argv[1:]
with log_file.open("a", encoding="utf-8") as handle:
    handle.write(json.dumps(args) + "\\n")

cmd = args[0] if args else ""
sub = args[1] if len(args) > 1 else ""
key = f"{cmd}:{sub}" if cmd in {"artifact", "bottle", "overlay"} else cmd

def load_state():
    if state_file.is_file():
        return json.loads(state_file.read_text(encoding="utf-8"))
    return {}

def save_state(data):
    state_file.write_text(json.dumps(data, indent=2), encoding="utf-8")

if behavior.get("fail_on") == key:
    print(f"MOCK FAILURE at {key}", file=sys.stderr)
    sys.exit(behavior.get("fail_code", 1))

if cmd == "preflight":
    state = load_state()
    state["crossover_build"] = "26.3.0.39832"
    state["crossover_version"] = "26.3.0"
    save_state(state)
    print(json.dumps({
        "crossover_build": "26.3.0.39832",
        "crossover_version": "26.3.0",
        "bottle": "uaro-crossover",
    }))
elif key == "artifact:fetch":
    art_dir = Path(os.environ["HOME"]) / "Games/UaRO-CrossOver-artifacts/crossover-26.3.0.39832"
    art_dir.mkdir(parents=True, exist_ok=True)
    state = load_state()
    state["artifact_dir"] = str(art_dir)
    save_state(state)
    print("PASS: fetched artifact")
elif cmd == "check-gecko":
    mode = behavior.get("gecko_mode", "pass")
    state = load_state()
    if mode == "deferred":
        state["gecko"] = {"payload": "pass", "bottle_marker": "missing"}
        save_state(state)
        print("ERROR: bottle marker missing", file=sys.stderr)
        sys.exit(1)
    elif mode == "missing_payload":
        state["gecko"] = {"payload": "missing", "bottle_marker": "unconfirmed"}
        save_state(state)
        print("ERROR: gecko payload missing", file=sys.stderr)
        sys.exit(1)
    else:
        state["gecko"] = {"payload": "pass", "bottle_marker": "pass"}
        save_state(state)
        print(json.dumps({"payload": "pass", "bottle_marker": "pass"}))
elif key == "overlay:probe":
    scope = "before"
    if "--probe-scope" in args:
        scope = args[args.index("--probe-scope") + 1]
    state = load_state()
    if scope == "before":
        affected = behavior.get("affected", "yes")
        clobbered = behavior.get("clobbered", "238")
        state["overlay_probe_before"] = "pass"
        state["overlay_probe_before_affected"] = affected
        state["overlay_probe_before_clobbered"] = clobbered
    else:
        state["overlay_probe_after"] = "pass"
    save_state(state)
    print(f"PASS: probe {scope}")
else:
    print(f"OK: {key}")
"""


class RunPhaseTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name) / "home"
        self.home.mkdir()
        self.game_dir = Path(self.tmp.name) / "uaRO"
        self.game_dir.mkdir()
        (self.game_dir / "setup.exe").write_bytes(b"stub")
        (self.game_dir / "uaRO.exe").write_bytes(b"stub")
        self.installer_zip = Path(self.tmp.name) / "UaRO_Setup.zip"
        self.installer_zip.write_bytes(b"zip")
        self.mock_cli = Path(self.tmp.name) / "mock-cli.py"
        self.mock_cli.write_text(MOCK_CLI_BODY, encoding="utf-8")
        self.mock_cli.chmod(self.mock_cli.stat().st_mode | stat.S_IEXEC)
        self.call_log = Path(self.tmp.name) / "calls.jsonl"
        self.state_file = self.home / "Library/Application Support/uaRO-CrossOver/state.json"

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def run_phase(self, args: list[str], behavior: dict | None = None) -> tuple[int, dict, list[list[str]]]:
        if self.call_log.exists():
            self.call_log.unlink()
        env = os.environ.copy()
        env["HOME"] = str(self.home)
        env["UARO_CLI_BIN"] = str(self.mock_cli)
        env["MOCK_CALL_LOG"] = str(self.call_log)
        env["MOCK_BEHAVIOR"] = json.dumps(behavior or {})
        proc = subprocess.run(
            ["zsh", str(CLI), *args],
            env=env,
            capture_output=True,
            text=True,
        )
        payload = json.loads(proc.stdout)
        calls = (
            [json.loads(line) for line in self.call_log.read_text(encoding="utf-8").splitlines() if line]
            if self.call_log.is_file()
            else []
        )
        return proc.returncode, payload, calls

    def write_state(self, data: dict) -> None:
        self.state_file.parent.mkdir(parents=True, exist_ok=True)
        self.state_file.write_text(json.dumps(data, indent=2), encoding="utf-8")

    def test_prepare_happy_path(self) -> None:
        rc, payload, calls = self.run_phase(
            ["phase-prepare", "--bottle", "uaro-crossover", "--installer-zip", str(self.installer_zip), "--json"]
        )
        self.assertEqual(rc, 0)
        self.assertEqual(payload["status"], "waiting_for_user")
        self.assertEqual(payload["crossover_build"], "26.3.0.39832")
        self.assertEqual(
            [c[0] for c in calls],
            ["preflight", "artifact", "bottle", "install"],
        )
        self.assertTrue(Path(payload["log_path"]).is_file())

    def test_prepare_stops_on_artifact_failure(self) -> None:
        rc, payload, calls = self.run_phase(
            ["phase-prepare", "--bottle", "uaro-crossover", "--installer-zip", str(self.installer_zip), "--json"],
            behavior={"fail_on": "artifact:fetch", "fail_code": 3},
        )
        self.assertEqual(rc, 3)
        self.assertEqual(payload["status"], "blocked")
        self.assertEqual(payload["failed_step"], "artifact-fetch")
        self.assertEqual([c[0] for c in calls], ["preflight", "artifact"])
        self.assertTrue(any("MOCK FAILURE" in line for line in payload["tail_lines"]))

    def test_configure_defers_gecko_marker_and_recommends_option_a(self) -> None:
        art_dir = self.home / "Games/UaRO-CrossOver-artifacts/crossover-26.3.0.39832"
        art_dir.mkdir(parents=True)
        self.write_state({"crossover_build": "26.3.0.39832", "artifact_dir": str(art_dir)})
        rc, payload, calls = self.run_phase(
            ["phase-configure", "--bottle", "uaro-crossover", "--game-dir", str(self.game_dir), "--json"],
            behavior={"gecko_mode": "deferred", "affected": "yes", "clobbered": "238"},
        )
        self.assertEqual(rc, 0)
        self.assertEqual(payload["status"], "needs_runtime_choice")
        self.assertEqual(payload["gecko_status"], "deferred_until_patcher")
        self.assertEqual(payload["recommended_route"], "option-a")
        self.assertEqual(
            [c[0] for c in calls],
            ["verify-registration", "patch-setup", "configure", "check-gecko", "overlay"],
        )

    def test_configure_blocks_on_missing_gecko_payload(self) -> None:
        art_dir = self.home / "Games/UaRO-CrossOver-artifacts/crossover-26.3.0.39832"
        art_dir.mkdir(parents=True)
        self.write_state({"crossover_build": "26.3.0.39832", "artifact_dir": str(art_dir)})
        rc, payload, calls = self.run_phase(
            ["phase-configure", "--bottle", "uaro-crossover", "--game-dir", str(self.game_dir), "--json"],
            behavior={"gecko_mode": "missing_payload"},
        )
        self.assertNotEqual(rc, 0)
        self.assertEqual(payload["status"], "blocked")
        self.assertEqual(payload["failed_step"], "check-gecko")
        self.assertNotIn("overlay", [c[0] for c in calls])

    def test_finalize_option_a_requires_confirm_flag(self) -> None:
        art_dir = self.home / "Games/UaRO-CrossOver-artifacts/crossover-26.3.0.39832"
        art_dir.mkdir(parents=True)
        self.write_state({"crossover_build": "26.3.0.39832", "artifact_dir": str(art_dir)})
        rc, payload, calls = self.run_phase(
            ["phase-finalize", "--bottle", "uaro-crossover", "--game-dir", str(self.game_dir), "--route", "option-a", "--json"]
        )
        self.assertEqual(rc, 2)
        self.assertEqual(payload["status"], "blocked")
        self.assertEqual(payload["failed_step"], "confirm-gate")
        self.assertEqual(calls, [])

    def test_finalize_option_a_happy_path(self) -> None:
        art_dir = self.home / "Games/UaRO-CrossOver-artifacts/crossover-26.3.0.39832"
        art_dir.mkdir(parents=True)
        self.write_state({"crossover_build": "26.3.0.39832", "artifact_dir": str(art_dir)})
        rc, payload, calls = self.run_phase(
            [
                "phase-finalize",
                "--bottle",
                "uaro-crossover",
                "--game-dir",
                str(self.game_dir),
                "--route",
                "option-a",
                "--confirm-app-change",
                "--json",
            ]
        )
        self.assertEqual(rc, 0)
        self.assertEqual(payload["status"], "ok")
        self.assertEqual(payload["route"], "option-a")
        self.assertEqual(
            [c[0] for c in calls],
            ["deploy-app", "overlay", "build-launchers", "verify-registration"],
        )

    def test_finalize_option_b_happy_path(self) -> None:
        art_dir = self.home / "Games/UaRO-CrossOver-artifacts/crossover-26.3.0.39832"
        art_dir.mkdir(parents=True)
        self.write_state({"crossover_build": "26.3.0.39832", "artifact_dir": str(art_dir)})
        rc, payload, calls = self.run_phase(
            [
                "phase-finalize",
                "--bottle",
                "uaro-crossover",
                "--game-dir",
                str(self.game_dir),
                "--route",
                "option-b",
                "--json",
            ]
        )
        self.assertEqual(rc, 0)
        self.assertEqual(payload["status"], "ok")
        self.assertEqual(
            [(c[0], c[1] if len(c) > 1 else "") for c in calls[:3]],
            [("overlay", "build"), ("artifact", "verify"), ("overlay", "verify")],
        )

    def test_finalize_stock_rejects_affected_baseline(self) -> None:
        self.write_state({
            "overlay_probe_before_affected": "yes",
            "overlay_probe_before_clobbered": "238",
        })
        rc, payload, calls = self.run_phase(
            ["phase-finalize", "--bottle", "uaro-crossover", "--game-dir", str(self.game_dir), "--route", "stock", "--json"]
        )
        self.assertEqual(rc, 1)
        self.assertEqual(payload["status"], "blocked")
        self.assertEqual(payload["failed_step"], "stock-gate")
        self.assertEqual(calls, [])


if __name__ == "__main__":
    unittest.main()
