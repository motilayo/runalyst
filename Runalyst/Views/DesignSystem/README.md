# DesignSystem

`Runalyst/Views/DesignSystem/` owns the shared visual tokens, Liquid Glass card surface primitives, Sweaty Hands touch-target controls, and universal Glass-Box modal sheet used across Runalyst's iOS views. It explicitly does **not** own sports-science calculations, SwiftData queries, HealthKit sync, or feature-specific business logic (all computed in `RunalystCore` and upstream engines/models).

## Architecture & Data Flow

```text
RunalystCore / Models (metric values, MetricExplainerInfo, MetricDetailExplainer)
        |
        v
DesignSystem Primitives (stateless SwiftUI views & modifiers)
  - RunalystDesignTokens.swift   -> Canonical SF Symbols & subconscious color tokens
  - LiquidGlassCard.swift        -> .liquidGlass(...) modifier & LiquidGlassCard container
  - MiniStatTile.swift           -> 44pt+ monospaced metric tile with VoiceOver summary
  - PillFilterStrip.swift        -> 44pt+ haptic horizontal category pill strip
  - GlassBoxExplainerSheet.swift -> 3-section Glass-Box formula & target bottom sheet
        |
        v
Upstream Consumers: Runalyst/Views/ & Runalyst/Views/Components/
```

- Parent layer: [`../README.md`](../README.md)
- Sibling shared UI components: [`../Components/README.md`](../Components/README.md)

## Module / File Map

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `RunalystDesignTokens.swift` | `RunalystIcon`, `RunalystColor` | Centralizes SF Symbol names and subconscious data-binding color tokens (`heartRate`, `pace`, `cadence`, `coach`, `indoor`, `outdoor`, `warning`, `hills`) plus `forClassification(_:isIndoor:)` mappers. |
| `LiquidGlassCard.swift` | `LiquidGlassModifier`, `View.liquidGlass(...)`, `LiquidGlassCard` | Implements adaptive Light/Dark Mode card surfaces with optional ambient glow orb, top-leading specular rim gradient, hairline structural border, and continuous corner radius. |
| `MiniStatTile.swift` | `MiniStatTile` | Renders a standardized metric cell (`title`, `value`, `unit`, `icon`, `accentColor`) with `>= 44pt` height, `.monospacedDigit()`, `SF Pro Rounded`, and combined VoiceOver labeling. |
| `PillFilterStrip.swift` | `PillFilterStrip` | Renders a horizontal scrollable capsule filter strip with `>= 44pt` button hit targets and `UIImpactFeedbackGenerator(style: .light)` tactile feedback on selection. |
| `GlassBoxExplainerSheet.swift` | `GlassBoxExplainerSheet` | Presents a `.medium`/`.large` bottom sheet unpacking any metric into "What It Is", "Why It Matters", and "How Runalyst Calculates It" (with optional monospace `formula` and `targetRange` boxes), initialized directly or from `MetricExplainerInfo` / `MetricDetailExplainer`. |

## Key Invariants & Contracts

- **Subconscious Data-Binding Color Tokens (`RunalystColor`)**:
  - Heart Rate: Neon Pink (`Color(red: 1.0, green: 0.18, blue: 0.33)`, `#FF2D55`)
  - Pace / Indoor: Electric Blue (`Color(red: 0.0, green: 0.48, blue: 1.0)`, `#007AFF`)
  - Cadence / Outdoor: Vibrant Green (`Color(red: 0.20, green: 0.78, blue: 0.35)`, `#34C759`)
  - Coach: Violet (`Color(red: 0.69, green: 0.32, blue: 0.87)`, `#AF52DE`)
  - Classification badges map `"Easy Run"`, `"Steady Effort"`, `"Tempo Run"`, `"Intervals"`, `"Long Run"`, `"Progression Run"`, `"Recovery Run"`, `"Hill Repeats"`, and `"Fartlek"` to deterministic icons and colors (overridden to `indoor` icon/color when `isIndoor == true`).
- **Sweaty Hands UX Geometry & Typography**:
  - Interactive controls (`PillFilterStrip` buttons, `GlassBoxExplainerSheet` Done button) and `MiniStatTile` enforce `.frame(minHeight: 44)` hit targets.
  - Numeric readouts use `.font(.system(..., design: .rounded))` paired with `.monospacedDigit()` to eliminate horizontal jitter.
  - Tactile feedback (`UIImpactFeedbackGenerator(style: .light)`) fires on pill taps and sheet dismissal.
- **Light vs. Dark Mode Liquid Glass Contrast**:
  - `LiquidGlassModifier` uses `Color(UIColor.secondarySystemGroupedBackground)` in Light Mode for crisp contrast against `systemGroupedBackground`, and `.ultraThinMaterial` (or caller-supplied `Material`) with `Color.white` specular highlights in Dark Mode.
- **Zero Domain Thresholds**: All 5 files are pure SwiftUI presentation primitives (`import SwiftUI` only) and must never contain physiological thresholds or training math (`./assay.sh` Gate 1c).

## Verification & Gotchas

Run the Assay Reverse Air-Gap check and SwiftLint against `Runalyst/Views`:

```bash
./assay.sh
swiftlint --strict Runalyst/Views/DesignSystem
```

Gotchas:
- **`MiniStatTile.effectiveAccentColor`**: Currently returns `accentColor` identically in Light and Dark modes (a Light-mode darkening branch is a stubbed placeholder), so verify custom accent legibility in Light Mode visually.
- **Public API surface**: Types in `DesignSystem/` are declared `public` for reuse across views, whereas most top-level views in `Runalyst/Views/` are `internal`.
- **Accessibility**: `MiniStatTile` uses `.accessibilityElement(children: .ignore)` with a combined label (`"\(title): \(value) \(unit ?? "")"`); update the label format if adding secondary badges inside the tile.
