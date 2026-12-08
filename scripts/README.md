# scripts

`scripts/` is Runalyst's Python automation and developer-tooling layer owning offline CoreML synthetic data generation and training, paired iPhone + Apple Watch simulator Wind Tunnel orchestration, and App Store / website screenshot and video production. It explicitly does **not** own production Swift sports science (`../RunalystCore/README.md`), iOS/watchOS runtime code (`../Runalyst/README.md`, `../RunalystWatch/README.md`), or Xcode Cloud hooks (`../ci_scripts/README.md`).

## Architecture & Data Flow

```text
1. CoreML Pipeline (.github/workflows/generate-seed-data.yml)
   generate_seed_runs.py ---> CoreML_Training_Data_v6.csv + CoreML_Testing_Data_v6.csv (40,000 rows)
     ---> train_model.py ---> RandomForestClassifier ---> ../RunalystClassifier.mlmodel

2. Paired Simulator Wind Tunnel (../RunalystWatch/Debug/README.md)
   wind_tunnel.py ---> xcodebuild (Runalyst + RunalystWatch) ---> simctl launch (--scenario, --speed, --seed)
     ---> /tmp/runalyst_wind_tunnel/<timestamp>/<scenario>/{wind_tunnel_report.json, *.png, *.log}

3. App Store & Website Media Pipeline (../Media/README.md, ../website/README.md)
   capture_raw_screenshots.py  ---> Media/Screenshots/{iPhone_Raw,iPad_Raw}/*.png
     |---> generate_app_store_screenshots.py ---> Media/Screenshots/AppStore*/ + website/assets/images/
     |---> generate_ipad_screenshots.py      ---> Media/Screenshots/iPad_*/
     |       ---> generate_promo_video.py / generate_ipad_promo_video.py
     |              ---> Media/PromoVideo/*.mp4 + website/assets/videos/{promo_landscape,promo_ipad_landscape}.mp4
   record_app_previews.py ---> /tmp/raw_{iphone,ipad}_tour.mp4
     ---> encode_app_previews.py ---> Media/AppStorePreviews/*.mp4 + website/assets/videos/app_tour_web.mp4
```

- Repository overview: [`../README.md`](../README.md)
- Sibling layers: [`../Runalyst/README.md`](../Runalyst/README.md) · [`../Runalyst/Engine/README.md`](../Runalyst/Engine/README.md) · [`../RunalystWatch/Debug/README.md`](../RunalystWatch/Debug/README.md) · [`../Media/README.md`](../Media/README.md) · [`../website/README.md`](../website/README.md)

## Module / File Map

### CoreML Synthetic Training Pipeline

| File | Entry Points / Key Symbols | Responsibility |
| :--- | :--- | :--- |
| [`generate_seed_runs.py`](generate_seed_runs.py) | `generate_smooth_seed_data`, `export_v6_dataset` | Synthesizes 35,000 training + 5,000 test rows across 11 taxonomic classes and 4 runner stages (`CoreML_Training_Data_v6.csv`, `CoreML_Testing_Data_v6.csv`). |
| [`train_model.py`](train_model.py) | `train_and_export` | Trains a `RandomForestClassifier` (`n_estimators=150`, `max_depth=14`, `random_state=42`) on 11 features, runs a 10-case validation suite, and exports `RunalystClassifier.mlmodel` via `coremltools`. |

### Paired Simulator Wind Tunnel

| File | Entry Points / Key Symbols | Responsibility |
| :--- | :--- | :--- |
| [`wind_tunnel.py`](wind_tunnel.py) | `find_paired_simulators`, `build_and_install`, `run_scenario`, `main` | Boots paired iPhone + Apple Watch simulators, builds/installs `#if DEBUG` apps, runs 6 scenarios (`ALL_SCENARIOS`), captures screenshots/OSLogs, and prints pass/fail scorecards. |

### App Store & Website Media Production

| File | Entry Points / Key Symbols | Responsibility |
| :--- | :--- | :--- |
| [`capture_raw_screenshots.py`](capture_raw_screenshots.py) | `get_booted_device_id`, `capture_device` | Boots/targets booted iPhone & iPad simulators, triggers `RUNALYST_FORCE_SEED`, cycles 7 `RUNALYST_PREVIEW_SCREEN` routes, and saves raw PNGs under `Media/Screenshots/`. |
| [`generate_app_store_screenshots.py`](generate_app_store_screenshots.py) | `frame_screenshot`, `render_portrait_card`, `render_landscape_card` | Composites raw iPhone screenshots into 8 App Store/iPhone Duo resolution folders under `Media/Screenshots/` and copies portrait cards to `website/assets/images/`. |
| [`generate_ipad_screenshots.py`](generate_ipad_screenshots.py) | `frame_device`, `render_ipad_portrait`, `render_ipad_landscape` | Composites raw iPad screenshots into 4 iPad App Store sizes (`2048x2732`, `2064x2752`, `2732x2048`, `2752x2064`) under `Media/Screenshots/`. |
| [`record_app_previews.py`](record_app_previews.py) | `setup_simulator`, `record_tour` | Launches `com.runalyzer.Runalyzer` with `RUNALYST_PREVIEW_SCREEN=AUTO_TOUR` and records 32s H.264 raw videos to `/tmp/raw_{iphone,ipad}_tour.mp4`. |
| [`encode_app_previews.py`](encode_app_previews.py) | `encode_video`, `main` | Transcodes `/tmp/raw_{iphone,ipad}_tour.mp4` via `ffmpeg`/`ffprobe` into 10 App Store Preview MP4s (`25.0s`, 30fps CFR, AAC stereo) and copies `886x1920` to `website/assets/videos/app_tour_web.mp4`. |
| [`generate_promo_video.py`](generate_promo_video.py) | `render_camera_frame`, `draw_title_card` | Renders a 25s 30fps Ken Burns promo video from iPhone App Store cards into `Media/PromoVideo/Runalyst_Promo_{9x16,16x9}.mp4` and `website/assets/videos/promo_landscape.mp4`. |
| [`generate_ipad_promo_video.py`](generate_ipad_promo_video.py) | `render_ipad_frame`, `draw_title_card` | Renders a 25s 30fps 1920x1080 Ken Burns promo video from iPad App Store cards into `Media/PromoVideo/Runalyst_Promo_iPad_16x9.mp4` and `website/assets/videos/promo_ipad_landscape.mp4`. |

## Key Invariants & Contracts

- **11-Feature / 11-Class CoreML Contract**: `generate_seed_runs.py` and `train_model.py` must stay in lockstep on the exact 11 features (`paceDelta`, `hrDelta`, `percentZone4`, `cadenceDelta`, `verticalOscillation`, `cv`, `paceSlope`, `runnerStage`, `durationMinutes`, `cadenceCV`, `hrCV`) and 11 `targetClass` labels consumed by `ModelManager` (`../Runalyst/Engine/README.md`). Tight synthetic variance in `generate_seed_runs.py` prevents class-boundary bleed.
- **Wind Tunnel Scenario & Seed Determinism**: `wind_tunnel.py` defines 6 canonical scenario IDs (`treadmill_pk97`, `treadmill_incline_trap`, `track_400m_intervals`, `road_urban_stops`, `trail_rolling_climbs`, `overreaching_strain_gate`), defaults to `--speed 20.0` and `--seed 42`, and polls the app's `Documents/wind_tunnel_report.json` until completion or `--timeout` (default `240`s).
- **App Store Video Compliance**: `encode_app_previews.py` enforces H.264 High Profile Level 4.2, `yuv420p`, 30fps CFR, `+faststart`, and an explicit stereo 44.1 kHz AAC track (`anullsrc`), asserting duration within `15.0 <= duration <= 30.0` via `ffprobe`.
- **Bundle ID & Preview Routing**: `capture_raw_screenshots.py`, `record_app_previews.py`, and `wind_tunnel.py` target `BUNDLE_ID = "com.runalyzer.Runalyzer"` (and `com.runalyzer.Runalyzer.watchkitapp` on Watch) via `xcrun simctl` defaults/env vars (`RUNALYST_PREVIEW_SCREEN`, `RUNALYST_FORCE_SEED`).

## Verification & Gotchas

Run the CoreML seed synthesis + training + 10-case validation suite:

```bash
python3 scripts/generate_seed_runs.py
python3 scripts/train_model.py
```

Run the Wind Tunnel simulator suite (requires paired iPhone + Watch simulators and Xcode):

```bash
python3 scripts/wind_tunnel.py --scenario treadmill_pk97 --speed 20
python3 scripts/wind_tunnel.py --suite all --skip-build
```

Check syntax of all Python scripts without running simulators or training:

```bash
python3 -m py_compile scripts/*.py
```

Gotchas:
- **`train_model.py` validation print vs exit code**: `train_model.py` prints a warning when any of its 10 `test_cases` fail (`if not all_passed: print(...)`), but still exits `0` and saves `RunalystClassifier.mlmodel` at repo root. Also note `Runalyst/` contains a separate `PersonalizedRunClassifier.mlmodel` alongside repo-root `RunalystClassifier.mlmodel`.
- **Media script dependencies & hard-coded macOS paths**: Screenshot/promo scripts require `Pillow` (`PIL`), macOS system fonts (`/System/Library/Fonts/SFNS.ttf`, `SFNSRounded.ttf`, `HelveticaNeue.ttc`), and `ffmpeg`/`ffprobe` (`encode_app_previews.py`, `generate_*_promo_video.py`). `generate_app_store_screenshots.py` now uses `RunalystWatch` copy, while `generate_ipad_screenshots.py` line 150 still mentions `"Apple Watch WorkoutKit export"`.
- **Simulator recording handoff**: `encode_app_previews.py` reads hardcoded `/tmp/raw_iphone_tour.mp4` and `/tmp/raw_ipad_tour.mp4` created by `record_app_previews.py`, and `capture_raw_screenshots.py` falls back to hardcoded simulator UUIDs if no booted iPhone/iPad is detected.
- **Working directory / output paths**: `generate_seed_runs.py` and `train_model.py` write `CoreML_*_Data_v6.csv` and `RunalystClassifier.mlmodel` to the repository root (when `scripts/` exists under `repo_root`), and `.github/workflows/generate-seed-data.yml` uploads them as workflow artifacts rather than committing them.
