#!/usr/bin/env python3
"""Runalyst Virtual Runner Wind Tunnel CLI Orchestrator.

Bootstraps paired iPhone + Apple Watch simulators, launches `#if DEBUG` Wind Tunnel
scenarios across Indoor Treadmill, Outdoor Track, Outdoor Road, and Outdoor Trail
environments, captures synchronized screenshots and OSLogs, and grades output via
`Documents/wind_tunnel_report.json`.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

IPHONE_BUNDLE_ID = "com.runalyzer.Runalyzer"
WATCH_BUNDLE_ID = "com.runalyzer.Runalyzer.watchkitapp"
PROJECT_PATH = "Runalyst.xcodeproj"

ALL_SCENARIOS = [
    "treadmill_pk97",
    "treadmill_incline_trap",
    "track_400m_intervals",
    "road_urban_stops",
    "trail_rolling_climbs",
    "overreaching_strain_gate",
]

APPROX_SCENARIO_SIM_SECONDS = {
    "treadmill_pk97": 2700.0,
    "treadmill_incline_trap": 1500.0,
    "track_400m_intervals": 1370.0,
    "road_urban_stops": 1500.0,
    "trail_rolling_climbs": 1560.0,
    "overreaching_strain_gate": 900.0,
}


def run_cmd(
    cmd: list[str],
    env: dict[str, str] | None = None,
    check: bool = True,
    capture: bool = True,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        env=env,
        check=check,
        text=True,
        capture_output=capture,
    )


def find_paired_simulators() -> tuple[str, str, str, str]:
    """Return (iphone_udid, iphone_name, watch_udid, watch_name) for the best active Watch+Phone pair."""
    res = run_cmd(["xcrun", "simctl", "list", "pairs", "-j"])
    data = json.loads(res.stdout)
    pairs = data.get("pairs", {})

    dev_res = run_cmd(["xcrun", "simctl", "list", "devices", "-j"])
    devices_by_runtime = json.loads(dev_res.stdout).get("devices", {})
    device_lookup: dict[str, dict[str, Any]] = {}
    for dev_list in devices_by_runtime.values():
        for d in dev_list:
            device_lookup[d["udid"]] = d

    candidates: list[tuple[int, str, str, str, str]] = []
    for pair in pairs.values():
        watch_info = pair.get("watch", {})
        phone_info = pair.get("phone", {})
        w_udid = watch_info.get("udid")
        p_udid = phone_info.get("udid")
        if not w_udid or not p_udid:
            continue
        w_dev = device_lookup.get(w_udid, {})
        p_dev = device_lookup.get(p_udid, {})
        if not w_dev.get("isAvailable", True) or not p_dev.get("isAvailable", True):
            continue

        score = 0
        if w_dev.get("state") == "Booted":
            score += 4
        if p_dev.get("state") == "Booted":
            score += 4
        if "active" in str(pair.get("state", "")).lower():
            score += 2
        if "Pro Max" in p_dev.get("name", ""):
            score += 1
        candidates.append((
            score,
            p_udid,
            p_dev.get("name", p_udid),
            w_udid,
            w_dev.get("name", w_udid),
        ))

    if not candidates:
        raise RuntimeError("No available paired Apple Watch + iPhone simulators found.")

    candidates.sort(key=lambda item: item[0], reverse=True)
    _, p_udid, p_name, w_udid, w_name = candidates[0]
    return p_udid, p_name, w_udid, w_name


def boot_pair(iphone_udid: str, watch_udid: str) -> None:
    for udid in (iphone_udid, watch_udid):
        subprocess.run(["xcrun", "simctl", "boot", udid], capture_output=True, text=True)
    for udid in (iphone_udid, watch_udid):
        run_cmd(["xcrun", "simctl", "bootstatus", udid, "-b"])


def resolve_app_path(scheme: str, destination_udid: str) -> Path:
    res = run_cmd([
        "xcodebuild",
        "-project", PROJECT_PATH,
        "-scheme", scheme,
        "-configuration", "Debug",
        "-destination", f"id={destination_udid}",
        "-showBuildSettings",
    ])
    settings: dict[str, str] = {}
    for line in res.stdout.splitlines():
        if " = " in line:
            k, v = line.split(" = ", 1)
            settings[k.strip()] = v.strip()
    target_dir = settings.get("TARGET_BUILD_DIR")
    product_name = settings.get("FULL_PRODUCT_NAME")
    if not target_dir or not product_name:
        raise RuntimeError(f"Could not resolve built .app path for scheme {scheme}")
    return Path(target_dir) / product_name


def build_and_install(iphone_udid: str, watch_udid: str, skip_build: bool, out_dir: Path) -> None:
    if not skip_build:
        print("==> Building Runalyst (iOS Debug)...")
        ios_build = run_cmd([
            "xcodebuild", "build",
            "-project", PROJECT_PATH,
            "-scheme", "Runalyst",
            "-configuration", "Debug",
            "-destination", f"id={iphone_udid}",
        ], check=False)
        (out_dir / "build_ios.log").write_text(ios_build.stdout + "\n" + ios_build.stderr)
        if ios_build.returncode != 0:
            raise RuntimeError(f"iOS build failed. See {out_dir / 'build_ios.log'}")

        print("==> Building RunalystWatch (watchOS Debug)...")
        watch_build = run_cmd([
            "xcodebuild", "build",
            "-project", PROJECT_PATH,
            "-scheme", "RunalystWatch",
            "-configuration", "Debug",
            "-destination", f"id={watch_udid}",
        ], check=False)
        (out_dir / "build_watch.log").write_text(watch_build.stdout + "\n" + watch_build.stderr)
        if watch_build.returncode != 0:
            raise RuntimeError(f"watchOS build failed. See {out_dir / 'build_watch.log'}")

    ios_app = resolve_app_path("Runalyst", iphone_udid)
    watch_app = resolve_app_path("RunalystWatch", watch_udid)
    print(f"==> Installing {ios_app.name} and {watch_app.name}...")
    run_cmd(["xcrun", "simctl", "install", iphone_udid, str(ios_app)])
    run_cmd(["xcrun", "simctl", "install", watch_udid, str(watch_app)])


def prepare_simulators(
    iphone_udid: str,
    watch_udid: str,
    scenario_id: str,
    speed: float,
    seed: int,
) -> Path:
    for udid, bundle in ((iphone_udid, IPHONE_BUNDLE_ID), (watch_udid, WATCH_BUNDLE_ID)):
        for svc in ("location-always", "location", "motion"):
            subprocess.run(["xcrun", "simctl", "privacy", udid, "grant", svc, bundle], capture_output=True)

    for key in (
        "cachedWatchPacingContext",
        "localCompletedDayString",
        "localCompletedSummaryLabel",
    ):
        subprocess.run(
            ["xcrun", "simctl", "spawn", watch_udid, "defaults", "delete", WATCH_BUNDLE_ID, key],
            capture_output=True,
        )
    subprocess.run(
        [
            "xcrun", "simctl", "spawn", iphone_udid,
            "defaults", "delete", IPHONE_BUNDLE_ID, "lastDismissedWatchSnapshotEpoch",
        ],
        capture_output=True,
    )

    defaults_cmds = [
        ("defaults", "write", IPHONE_BUNDLE_ID, "hasCompletedOnboarding", "-bool", "true"),
        ("defaults", "write", IPHONE_BUNDLE_ID, "hasCompletedOnboardingAssessment", "-bool", "true"),
        ("defaults", "write", IPHONE_BUNDLE_ID, "useMetricSystem", "-bool", "true"),
        ("defaults", "write", IPHONE_BUNDLE_ID, "windTunnelScenario", "-string", scenario_id),
        ("defaults", "write", IPHONE_BUNDLE_ID, "windTunnelTimeScale", "-string", str(speed)),
        ("defaults", "write", IPHONE_BUNDLE_ID, "windTunnelSeed", "-string", str(seed)),
    ]
    for cmd in defaults_cmds:
        run_cmd(["xcrun", "simctl", "spawn", iphone_udid, *cmd], check=False)

    watch_defaults_cmds = [
        ("defaults", "write", WATCH_BUNDLE_ID, "useMetricSystem", "-bool", "true"),
        ("defaults", "write", WATCH_BUNDLE_ID, "windTunnelScenario", "-string", scenario_id),
        ("defaults", "write", WATCH_BUNDLE_ID, "windTunnelTimeScale", "-string", str(speed)),
        ("defaults", "write", WATCH_BUNDLE_ID, "windTunnelSeed", "-string", str(seed)),
    ]
    for cmd in watch_defaults_cmds:
        run_cmd(["xcrun", "simctl", "spawn", watch_udid, *cmd], check=False)

    container_res = run_cmd([
        "xcrun", "simctl", "get_app_container", iphone_udid, IPHONE_BUNDLE_ID, "data"
    ])
    data_dir = Path(container_res.stdout.strip())
    report_path = data_dir / "Documents" / "wind_tunnel_report.json"
    if report_path.exists():
        report_path.unlink()
    return report_path


def cleanup_wind_tunnel_defaults(iphone_udid: str, watch_udid: str) -> None:
    for udid, bundle in ((iphone_udid, IPHONE_BUNDLE_ID), (watch_udid, WATCH_BUNDLE_ID)):
        for key in ("windTunnelScenario", "windTunnelTimeScale", "windTunnelSeed"):
            subprocess.run(
                ["xcrun", "simctl", "spawn", udid, "defaults", "delete", bundle, key],
                capture_output=True,
            )


def capture_screenshot(udid: str, path: Path) -> None:
    subprocess.run(["xcrun", "simctl", "io", udid, "screenshot", str(path)], capture_output=True)


def run_scenario(
    scenario_id: str,
    speed: float,
    seed: int,
    timeout_sec: int,
    iphone_udid: str,
    watch_udid: str,
    out_dir: Path,
) -> tuple[bool, dict[str, Any] | None]:
    scen_dir = out_dir / scenario_id
    scen_dir.mkdir(parents=True, exist_ok=True)

    subprocess.run(["xcrun", "simctl", "terminate", watch_udid, WATCH_BUNDLE_ID], capture_output=True)
    subprocess.run(["xcrun", "simctl", "terminate", iphone_udid, IPHONE_BUNDLE_ID], capture_output=True)
    report_path = prepare_simulators(iphone_udid, watch_udid, scenario_id, speed, seed)

    iphone_log_f = open(scen_dir / "iphone_oslog.txt", "w")
    watch_log_f = open(scen_dir / "watch_oslog.txt", "w")
    iphone_log_proc = subprocess.Popen(
        [
            "xcrun", "simctl", "spawn", iphone_udid, "log", "stream",
            "--style", "compact",
            "--level", "info",
            "--predicate", 'subsystem CONTAINS "runalyz" OR process CONTAINS "Runalyst"',
        ],
        stdout=iphone_log_f,
        stderr=subprocess.STDOUT,
    )
    watch_log_proc = subprocess.Popen(
        [
            "xcrun", "simctl", "spawn", watch_udid, "log", "stream",
            "--style", "compact",
            "--level", "info",
            "--predicate", 'subsystem CONTAINS "runalyz" OR process CONTAINS "Runalyst"',
        ],
        stdout=watch_log_f,
        stderr=subprocess.STDOUT,
    )

    try:
        env = os.environ.copy()
        env["SIMCTL_CHILD_RUNALYST_WIND_TUNNEL_SCENARIO"] = scenario_id
        env["SIMCTL_CHILD_RUNALYST_WIND_TUNNEL_TIME_SCALE"] = str(speed)
        env["SIMCTL_CHILD_RUNALYST_WIND_TUNNEL_SEED"] = str(seed)

        print(f"\n==> [{scenario_id}] Launching iPhone (speed={speed}x, seed={seed})...")
        run_cmd(
            ["xcrun", "simctl", "launch", "--terminate-running-process", iphone_udid, IPHONE_BUNDLE_ID],
            env=env,
        )
        time.sleep(4.0)

        is_outdoor = scenario_id.startswith(("track_", "road_", "trail_"))
        if is_outdoor:
            subprocess.run([
                "xcrun", "simctl", "location", watch_udid, "start",
                "--speed=2.85", "--interval=1",
                "37.7749,-122.4194", "37.7849,-122.4194",
            ], capture_output=True)

        subprocess.run(["xcrun", "simctl", "terminate", watch_udid, WATCH_BUNDLE_ID], capture_output=True)
        print(f"==> [{scenario_id}] Launching Watch...")
        run_cmd(
            ["xcrun", "simctl", "launch", "--terminate-running-process", watch_udid, WATCH_BUNDLE_ID],
            env=env,
        )

        expected_wall = APPROX_SCENARIO_SIM_SECONDS.get(scenario_id, 1500.0) / max(1.0, speed)
        mid_capture_done = False
        late_capture_done = False
        start_wall = time.monotonic()

        report_data: dict[str, Any] | None = None
        while time.monotonic() - start_wall < timeout_sec:
            elapsed_wall = time.monotonic() - start_wall
            if not mid_capture_done and elapsed_wall >= max(5.0, expected_wall * 0.35):
                capture_screenshot(watch_udid, scen_dir / "watch_live_mid.png")
                capture_screenshot(iphone_udid, scen_dir / "iphone_live_mid.png")
                mid_capture_done = True
            if not late_capture_done and elapsed_wall >= max(10.0, expected_wall * 0.75):
                capture_screenshot(watch_udid, scen_dir / "watch_live_late.png")
                capture_screenshot(iphone_udid, scen_dir / "iphone_live_late.png")
                late_capture_done = True

            if report_path.exists():
                try:
                    raw = report_path.read_text()
                    if raw.strip():
                        report_data = json.loads(raw)
                        break
                except json.JSONDecodeError:
                    pass
            time.sleep(1.0)

        time.sleep(1.5)
        capture_screenshot(watch_udid, scen_dir / "watch_debrief.png")
        capture_screenshot(iphone_udid, scen_dir / "iphone_post_run.png")

        if report_data is None:
            print(f"FAIL [{scenario_id}]: timed out after {timeout_sec}s waiting for {report_path}")
            return False, None

        (scen_dir / "wind_tunnel_report.json").write_text(json.dumps(report_data, indent=2))
        passed = bool(report_data.get("passed", False))
        print_scorecard(scenario_id, report_data)
        return passed, report_data
    finally:
        for proc in (iphone_log_proc, watch_log_proc):
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()
        iphone_log_f.close()
        watch_log_f.close()
        subprocess.run(["xcrun", "simctl", "terminate", watch_udid, WATCH_BUNDLE_ID], capture_output=True)
        subprocess.run(["xcrun", "simctl", "terminate", iphone_udid, IPHONE_BUNDLE_ID], capture_output=True)
        cleanup_wind_tunnel_defaults(iphone_udid, watch_udid)
        subprocess.run(["xcrun", "simctl", "location", watch_udid, "clear"], capture_output=True)
        subprocess.run(["xcrun", "simctl", "location", iphone_udid, "clear"], capture_output=True)


def print_scorecard(scenario_id: str, report: dict[str, Any]) -> None:
    status = "PASS" if report.get("passed") else "FAIL"
    wall = report.get("wallClockSeconds", 0.0)
    print(f"\n--- Wind Tunnel Scorecard [{scenario_id}] -> {status} ({wall:.1f}s) ---")
    for item in report.get("assertions", []):
        mark = "PASS" if item.get("passed") else "FAIL"
        print(f"  [{mark}] {item.get('name')}: expected={item.get('expected')} | actual={item.get('actual')}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Runalyst Virtual Runner Wind Tunnel CLI")
    parser.add_argument("--scenario", action="append", help="Scenario ID to execute (repeatable)")
    parser.add_argument("--suite", choices=["all"], help="Run full scenario suite")
    parser.add_argument("--speed", type=float, default=20.0, help="Time acceleration factor (1.0 to 60.0)")
    parser.add_argument("--seed", type=int, default=42, help="Deterministic PRNG seed")
    parser.add_argument("--skip-build", action="store_true", help="Skip xcodebuild step and reuse latest build")
    parser.add_argument("--output-dir", type=str, default=None, help="Output directory for reports/screenshots/logs")
    parser.add_argument("--timeout", type=int, default=240, help="Per-scenario timeout in seconds")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    scenarios: list[str]
    if args.suite == "all":
        scenarios = ALL_SCENARIOS
    elif args.scenario:
        scenarios = args.scenario
    else:
        scenarios = ["treadmill_pk97"]

    for s in scenarios:
        if s not in ALL_SCENARIOS:
            print(f"Unknown scenario '{s}'. Valid choices: {', '.join(ALL_SCENARIOS)}", file=sys.stderr)
            return 2

    ts = time.strftime("%Y%m%d_%H%M%S")
    out_dir = Path(args.output_dir) if args.output_dir else Path(f"/tmp/runalyst_wind_tunnel/{ts}")
    out_dir.mkdir(parents=True, exist_ok=True)

    iphone_udid, iphone_name, watch_udid, watch_name = find_paired_simulators()
    print(f"==> Using pair: {iphone_name} ({iphone_udid}) <-> {watch_name} ({watch_udid})")
    boot_pair(iphone_udid, watch_udid)
    build_and_install(iphone_udid, watch_udid, skip_build=args.skip_build, out_dir=out_dir)

    all_passed = True
    summary: list[dict[str, Any]] = []
    for scenario_id in scenarios:
        passed, report = run_scenario(
            scenario_id=scenario_id,
            speed=args.speed,
            seed=args.seed,
            timeout_sec=args.timeout,
            iphone_udid=iphone_udid,
            watch_udid=watch_udid,
            out_dir=out_dir,
        )
        all_passed = all_passed and passed
        summary.append({"scenario": scenario_id, "passed": passed, "report": report})

    (out_dir / "suite_summary.json").write_text(json.dumps(summary, indent=2))
    print(f"\n==> Wind Tunnel artifacts saved to: {out_dir}")
    return 0 if all_passed else 1


if __name__ == "__main__":
    sys.exit(main())
