# Runalyst Constitution: The Assay-Driven Engineering Model

## 1. Prime Directive
You are operating inside a strict **Assay-Driven Engineering Workspace**. Runalyst separates biomechanical math (Rapid Domain Discovery / Prospecting) from heavy iOS infrastructure (Industrial Extraction) using a strict Directory Air-Gap. 
- **The Core (`RunalystCore/`):** Pure, deterministic sports science. Optimize for speed and mathematical purity.
- **The Foundry (`Runalyst/` iOS App):** Heavy infrastructure. Adapters, persistence, UI, and AI routing.

## 2. The Laws of `RunalystCore` (The Reference Core)
When working inside the `RunalystCore` Local Swift Package, you must strictly obey these laws:
1. **The Air-Gap (Zero I/O & Frameworks):** You must NEVER import `HealthKit`, `SwiftData`, `CoreML`, `SwiftUI`, or `OSLog`. Only `Foundation` is allowed. Do not use wall-clock time (`Date()`); accept continuous `DateInterval` boundaries explicitly.
2. **Modularity Guideline (~500 LOC Soft Target — Never a Hard Rule):** Aim to keep files around ~500 lines of code by splitting genuinely distinct concerns into companion `<Module>+Extension.swift` files when natural, but **500 LOC is NEVER a hard limit**. Correctness, readability, and preserving existing edge-case logic always take priority over line count. Never compress code, delete guards, or make artificial cuts just to stay under 500 lines.
3. **Pure Math for Thin AI:** LLM tools (`OrthogonalToolsCore`) must return raw domain structs and enums (`RunDirective`, `SubjectiveDistressSignal`), never scripted conversational strings.
4. **Zero Tolerance Quality:** No force-unwraps (`!`). The core must pass `swiftlint --strict` with zero violations. **Never generate LaTeX** formatting (e.g., `$...$`, `\approx`) in comments or documentation.

## 3. The Laws of `Runalyst` (The Foundry)
When working inside the iOS App directory (`Runalyst/`), enforce the **Hollow Adapters**, **Hollow Views**, **Core-First Handshake**, and **"Sweaty Hands" UX** rules defined in [AGENTS.md](file:///Users/motilayo/workspace/runalyst/AGENTS.md) (Sections 0 & 4): zero physiological, duration-mapping, or zone-threshold math in `Runalyst/Views/`, `Runalyst/Models/`, or adapters—compute in `RunalystCore` first, then bind in the Foundry.

## 4. Workflow & Delegation
Follow the OpenSpec workflow (`openspec/` via the `openspec-*` skills) and the 4-Tier Engineering Org Hierarchy in [AGENTS.md](file:///Users/motilayo/workspace/runalyst/AGENTS.md) and `.agent/skills/engineering-org-delegation/SKILL.md`.

## 5. Autonomous Execution Loop
On every prompt altering the biomechanical core, execute this loop:
1. **Smelt/Recast:** Update the pure domain module cleanly within the 500-LOC mass limit (delegating via the Engineering Org Hierarchy).
2. **Run The Assay (`./assay.sh`):** Execute the root verification script. Self-heal immediately if linting, mass caps, or purity checks fail.
3. **Report:** Output a 3-bullet summary: What you transmuted, the resulting LOC vs 500 cap, and the crucible test result.