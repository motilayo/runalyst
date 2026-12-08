# ci_scripts

`ci_scripts/` holds Xcode Cloud lifecycle hook scripts executed automatically by Xcode Cloud runners during cloud builds and archives. It explicitly does **not** own GitHub Actions workflows (`.github/workflows/ci.yml`, `.github/workflows/release.yml`), SwiftLint/SwiftFormat rules, or local Assay verification (`../assay.sh`).

## Architecture & Data Flow

```text
Xcode Cloud Checkout (git clone)
  |
  v
ci_scripts/ci_post_clone.sh  ---> Environment check / optional pre-build setup
  |
  v
Xcode Cloud Build / Test / Archive (Runalyst.xcodeproj)
```

- Repository overview: [`../README.md`](../README.md)
- Sibling layers: [`../scripts/README.md`](../scripts/README.md) · [`../Runalyst/README.md`](../Runalyst/README.md) · [`../RunalystCore/README.md`](../RunalystCore/README.md)

## Module / File Map

| File | Trigger / Phase | Responsibility |
| :--- | :--- | :--- |
| [`ci_post_clone.sh`](ci_post_clone.sh) | Xcode Cloud `post-clone` (`#!/bin/sh`, `set -e`) | Logs checkout environment readiness; currently a lightweight stub with commented-out `brew install swiftlint` and `swiftlint lint --config ../.swiftlint.yml` lines. |

## Key Invariants & Contracts

- **Xcode Cloud Naming & Permissions**: Xcode Cloud discovers lifecycle hooks strictly by directory name (`ci_scripts/`) and exact script name (`ci_post_clone.sh`) with executable permissions (`-rwxr-xr-x`, POSIX `/bin/sh` shebang, and `set -e`).
- **GitHub CI Trigger Coupling**: `.github/workflows/ci.yml` includes `ci_scripts/**` in its `push` and `pull_request` path filters, so changes here trigger GitHub CI quality gates as well.

## Verification & Gotchas

Verify script syntax and executable bit locally:

```bash
sh -n ci_scripts/ci_post_clone.sh
ls -l ci_scripts/ci_post_clone.sh
```

Gotchas:
- **Relative config path**: Xcode Cloud executes `ci_post_clone.sh` with `ci_scripts/` as the working directory, which is why the commented SwiftLint invocation references `../.swiftlint.yml`. Uncommenting `brew install swiftlint` on every cloud build adds Homebrew latency unless cached or omitted.
- **No-op placeholder status**: Today `ci_post_clone.sh` only prints status banners; active lint/test/assay gates run via `./assay.sh` and `.github/workflows/ci.yml` rather than Xcode Cloud post-clone.
