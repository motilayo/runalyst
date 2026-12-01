import Foundation
import RunalystCore
import SwiftUI

extension PreRunDrill {
    static func iconName(for drillId: String?, title: String? = nil) -> String {
        if let idStr = drillId, let matched = PreRunDrillId(rawValue: idStr) {
            return matched.iconName
        }
        let lower = (title ?? drillId ?? "").lowercased()
        if lower.contains("cadence") || lower.contains("pyramid") {
            return RunalystIcon.cadencePyramids
        } else if lower.contains("interval") || lower.contains("rhythm") || lower.contains("clock") {
            return "clock.arrow.circlepath"
        } else if lower.contains("surge") || lower.contains("tempo") {
            return "flame.fill"
        } else if lower.contains("stride") {
            return "bolt.horizontal.fill"
        } else if lower.contains("hill") || lower.contains("bound") {
            return "mountain.2.fill"
        } else if lower.contains("flush") || lower.contains("aerobic") {
            return "lungs.fill"
        } else if lower.contains("zone 2") || lower.contains("zone2") || lower.contains("base builder") {
            return "heart.fill"
        } else if lower.contains("recovery") || lower.contains("jog") || lower.contains("shakeout") {
            return "lungs.fill"
        } else if lower.contains("fartlek") {
            return "waveform.path.ecg"
        } else if lower.contains("neuro") {
            return "sparkles"
        }
        return RunalystIcon.cadencePyramids
    }

    static func iconColor(for drillId: String?, title: String? = nil) -> Color {
        if let idStr = drillId, let matched = PreRunDrillId(rawValue: idStr) {
            return matched.iconColor
        }
        let lower = (title ?? drillId ?? "").lowercased()
        if lower.contains("cadence") {
            return .blue
        } else if lower.contains("interval") || lower.contains("rhythm") {
            return .purple
        } else if lower.contains("surge") || lower.contains("tempo") {
            return .orange
        } else if lower.contains("stride") {
            return .green
        } else if lower.contains("hill") || lower.contains("bound") {
            return .brown
        } else if lower.contains("flush") {
            return .teal
        } else if lower.contains("zone 2") || lower.contains("zone2") || lower.contains("base builder") {
            return .red
        } else if lower.contains("recovery") || lower.contains("jog") || lower.contains("shakeout") {
            return .mint
        } else if lower.contains("fartlek") {
            return .pink
        } else if lower.contains("neuro") {
            return .indigo
        }
        return .orange
    }

    func workString(for customDuration: DrillDuration) -> String {
        let sched = DrillScheduleCore.schedule(
            for: id.rawValue,
            durationMinutes: customDuration.rawValue,
            readinessState: "productive",
            isIndoor: isIndoor
        )
        return formatWorkString(from: sched, durationMinutes: customDuration.rawValue)
    }

    func recoveryString(for customDuration: DrillDuration) -> String {
        let sched = DrillScheduleCore.schedule(
            for: id.rawValue,
            durationMinutes: customDuration.rawValue,
            readinessState: "productive",
            isIndoor: isIndoor
        )
        return formatRecoveryString(from: sched)
    }

    var defaultWorkString: String {
        formatWorkString(from: coreSchedule, durationMinutes: duration.rawValue)
    }

    var defaultRecoveryString: String {
        formatRecoveryString(from: coreSchedule)
    }

    private func formatWorkString(from sched: DrillScheduleCore, durationMinutes: Int) -> String {
        switch id {
        case .aerobicFlush:
            return "\(durationMinutes) min steady"
        case .recoveryJog:
            return "\(durationMinutes) min easy"
        case .zone2Run:
            return "\(durationMinutes) min Zone 2 steady"
        default:
            let workSec = Int(sched.workSeconds)
            let durStr = workSec == 60 ? "1 min" : Self.formatShortDuration(workSec)
            let unit = id == .strides ? "strides" : "work"
            let rampSuffix = sched.rampLeadInSeconds > 0 ? " (+\(sched.rampLeadInSeconds)s ramp)" : ""
            return "\(sched.iterations) x \(durStr) \(unit)\(rampSuffix)"
        }
    }

    private func formatRecoveryString(from sched: DrillScheduleCore) -> String {
        guard sched.recoverySeconds > 0 else {
            return "No intervals"
        }
        let recSec = Int(sched.recoverySeconds)
        let durStr = (id == .fartlekPrimer && recSec == 60) ? "1 min" : Self.formatShortDuration(recSec)
        let mode: String
        if sched.isWalkRecovery {
            mode = "walk recovery"
        } else if id == .fartlekPrimer && !sched.isIndoor {
            mode = "easy recovery"
        } else {
            mode = "easy jog recovery"
        }
        return "\(durStr) \(mode)"
    }

    static func formatShortDuration(_ seconds: Int) -> String {
        if seconds >= 120 && seconds % 60 == 0 {
            return "\(seconds / 60) min"
        }
        return "\(seconds) sec"
    }

    var defaultEffortString: String {
        switch id {
        case .recoveryJog, .aerobicFlush: return "Zone 1 Active Recovery"
        case .zone2Run: return "Zone 2 Aerobic"
        case .cadencePyramids, .rhythmIntervals: return "Moderate / Zone 3"
        case .tempoSurges, .fartlekPrimer: return "Hard / Zone 4"
        case .strides, .neuromuscularPrimer, .hillBounds: return "Sprint / Zone 5"
        }
    }

    /// Structured plain-English phase summary line (e.g. "5m in • 20m steady • 5m out" or "2m in • 4x (30s / 45s) • 3m out").
    var structureSummary: String {
        coreSchedule.preciseStructureSummary
    }

    /// Punchy work representation suitable for compact 2x2 metric cells (e.g. "4x 30s", "Zone 2 Base").
    var shortWorkSummary: String {
        coreSchedule.shortWorkSummary
    }

    /// Punchy recovery representation suitable for compact 2x2 metric cells (e.g. "60s Walk", "60s Jog", "Continuous").
    var shortRecoverySummary: String {
        coreSchedule.shortRecoverySummary
    }
}
