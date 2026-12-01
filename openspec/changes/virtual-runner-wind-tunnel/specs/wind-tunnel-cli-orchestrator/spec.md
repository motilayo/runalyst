## ADDED Requirements

### Requirement: Single-Command Paired Simulator CLI Orchestrator
`scripts/wind_tunnel.py` SHALL automate paired Watch + iPhone simulator discovery/booting, Debug builds/installation, privacy grants, accelerated or `1x` scenario launches, keyframe screenshot + OSLog capture, oracle grading, and process teardown via a single CLI command.

#### Scenario: Running a named scenario on paired simulators
- **WHEN** an engineer or CI agent runs `python3 scripts/wind_tunnel.py --scenario treadmill_pk97 --speed 20 --seed 42`
- **THEN** the script SHALL resolve or boot an active paired Watch + iPhone simulator pair, build (unless `--skip-build`) and install `Runalyst` + `RunalystWatch`, grant `location` and `motion` privacy permissions, clear stale `wind_tunnel_report.json`, stream OSLogs, launch both apps with the scenario environment variables, capture Watch + iPhone screenshots (`watch_primer.png`, `watch_main.png`, `watch_debrief.png`, `iphone_live.png`, `iphone_post_run.png`), wait for `Documents/wind_tunnel_report.json`, print a human-readable assertion scorecard, and tear down background log processes and `simctl location` state cleanly.

#### Scenario: Multi-environment regression suite exit codes
- **WHEN** `python3 scripts/wind_tunnel.py --suite all` runs across all configured scenarios (covering Indoor Treadmill, Outdoor Track, Outdoor Road, and Outdoor Trail)
- **THEN** the CLI SHALL return exit code `0` if every scenario's `WindTunnelReport.passed == true`, and SHALL return non-zero exit code `1` if any oracle assertion fails or times out.

### Requirement: Fast Headless Core Wind Tunnel Suite in `./assay.sh`
`RunalystCore/Tests/RunalystCoreTests/WindTunnelTests.swift` SHALL run all virtual runner environment generators and oracle checks headlessly inside `swift test --package-path RunalystCore` and `./assay.sh` in under `2 seconds`.

#### Scenario: `./assay.sh` executes full Wind Tunnel physics and oracle matrix
- **WHEN** `./assay.sh` executes Gate 5 (`swift test --package-path RunalystCore`)
- **THEN** `WindTunnelTests` SHALL deterministically execute all 4 environment scenarios and planted adversarial traps through `FramboiseCore`, `TreadmillKinematicsCore`, `IntervalSegmenterCore`, `RunClassifierCore`, `AdaptivePacingCore`, `DrillEvaluationCore`, `TrainingZoneCore`, and `SessionHorizonCore` in `< 2.0s`.
