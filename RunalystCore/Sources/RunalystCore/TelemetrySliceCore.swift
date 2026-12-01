import Foundation

// MARK: - Telemetry Slice Core

/// Pure Foundation slicing utilities for time-series telemetry and bucketed intervals.
///
/// Used to partition combined sessions (e.g. Pre-Run Primer + Main Run) by elapsed offset
/// for post-sync drill evaluation, Framboise working stats, and synthesis.
public enum TelemetrySliceCore {

    // MARK: - Generic Offset Slicing

    /// Slices an arbitrary telemetry sequence `[T]` to elements falling inside `[startSeconds, endSeconds)`
    /// (or `[startSeconds, endSeconds]` when `includeUpperBound` is `true`).
    ///
    /// When `durationSeconds` is provided and positive for an element, its interval midpoint
    /// (`offset + duration / 2`) is tested against `[startSeconds, endSeconds)` to avoid boundary
    /// duplication or gaps across adjacent slices.
    public static func slice<T>(
        _ elements: [T],
        startSeconds: TimeInterval,
        endSeconds: TimeInterval? = nil,
        includeUpperBound: Bool = false,
        offsetSeconds: (T) -> TimeInterval,
        durationSeconds: ((T) -> TimeInterval)? = nil
    ) -> [T] {
        guard !elements.isEmpty else { return [] }
        if let endSeconds {
            if endSeconds < startSeconds { return [] }
            if endSeconds == startSeconds && !includeUpperBound { return [] }
        }

        return elements.filter { element in
            let baseOffset = offsetSeconds(element)
            let dur = durationSeconds?(element) ?? 0.0
            let effectiveOffset = dur > 0.0 ? (baseOffset + dur / 2.0) : baseOffset

            guard effectiveOffset >= startSeconds else { return false }
            if let endSeconds {
                return includeUpperBound ? (effectiveOffset <= endSeconds) : (effectiveOffset < endSeconds)
            }
            return true
        }
    }

    /// Slices an arbitrary timestamped sequence `[T]` relative to an explicit `workoutStart` date.
    public static func slice<T>(
        _ elements: [T],
        workoutStart: Date,
        startSeconds: TimeInterval,
        endSeconds: TimeInterval? = nil,
        includeUpperBound: Bool = false,
        timestamp: (T) -> Date,
        durationSeconds: ((T) -> TimeInterval)? = nil
    ) -> [T] {
        slice(
            elements,
            startSeconds: startSeconds,
            endSeconds: endSeconds,
            includeUpperBound: includeUpperBound,
            offsetSeconds: { timestamp($0).timeIntervalSince(workoutStart) },
            durationSeconds: durationSeconds
        )
    }

    /// Partitions `[T]` at `splitOffsetSeconds` into disjoint `(before, after)` arrays using
    /// half-open `[min, splitOffsetSeconds)` and `[splitOffsetSeconds, +inf)` intervals.
    public static func partition<T>(
        _ elements: [T],
        atOffsetSeconds splitOffsetSeconds: TimeInterval,
        offsetSeconds: (T) -> TimeInterval,
        durationSeconds: ((T) -> TimeInterval)? = nil
    ) -> (before: [T], after: [T]) {
        guard !elements.isEmpty else { return ([], []) }

        var before: [T] = []
        var after: [T] = []
        before.reserveCapacity(elements.count / 2)
        after.reserveCapacity(elements.count / 2)

        for element in elements {
            let baseOffset = offsetSeconds(element)
            let dur = durationSeconds?(element) ?? 0.0
            let effectiveOffset = dur > 0.0 ? (baseOffset + dur / 2.0) : baseOffset

            if effectiveOffset < splitOffsetSeconds {
                before.append(element)
            } else {
                after.append(element)
            }
        }
        return (before, after)
    }

    /// Partitions a timestamped sequence `[T]` relative to `workoutStart` at `splitOffsetSeconds`.
    public static func partition<T>(
        _ elements: [T],
        workoutStart: Date,
        atOffsetSeconds splitOffsetSeconds: TimeInterval,
        timestamp: (T) -> Date,
        durationSeconds: ((T) -> TimeInterval)? = nil
    ) -> (before: [T], after: [T]) {
        partition(
            elements,
            atOffsetSeconds: splitOffsetSeconds,
            offsetSeconds: { timestamp($0).timeIntervalSince(workoutStart) },
            durationSeconds: durationSeconds
        )
    }

    // MARK: - TelemetryBucket Slicing

    /// Slices `[TelemetryBucket]` to `[startSeconds, endSeconds)` anchored at `workoutStart`
    /// (defaulting to the earliest bucket timestamp when `workoutStart` is `nil`).
    public static func sliceBuckets(
        _ buckets: [TelemetryBucket],
        startSeconds: TimeInterval,
        endSeconds: TimeInterval? = nil,
        workoutStart: Date? = nil
    ) -> [TelemetryBucket] {
        guard let anchor = resolveAnchorDate(for: buckets, workoutStart: workoutStart) else {
            return []
        }
        return slice(
            buckets,
            workoutStart: anchor,
            startSeconds: startSeconds,
            endSeconds: endSeconds,
            timestamp: \.timestamp,
            durationSeconds: \.durationSeconds
        )
    }

    /// Splits `[TelemetryBucket]` into `(primer, mainRun)` partitions at `splitOffsetSeconds`.
    ///
    /// - Parameters:
    ///   - buckets: Full-workout telemetry buckets.
    ///   - splitOffsetSeconds: Elapsed seconds marking the end of the primer segment.
    ///   - workoutStart: Optional workout start timestamp; defaults to the earliest bucket timestamp.
    /// - Returns: Disjoint `(primer, mainRun)` bucket slices covering `[0, splitOffsetSeconds)` and `[splitOffsetSeconds, +inf)`.
    public static func splitBuckets(
        _ buckets: [TelemetryBucket],
        atOffsetSeconds splitOffsetSeconds: TimeInterval,
        workoutStart: Date? = nil
    ) -> (primer: [TelemetryBucket], mainRun: [TelemetryBucket]) {
        guard !buckets.isEmpty else { return ([], []) }
        guard splitOffsetSeconds > 0 else { return ([], buckets) }
        guard let anchor = resolveAnchorDate(for: buckets, workoutStart: workoutStart) else {
            return ([], [])
        }
        let result = partition(
            buckets,
            workoutStart: anchor,
            atOffsetSeconds: splitOffsetSeconds,
            timestamp: \.timestamp,
            durationSeconds: \.durationSeconds
        )
        return (primer: result.before, mainRun: result.after)
    }

    // MARK: - IntervalPhaseSegment Slicing

    /// Slices `[IntervalPhaseSegment]` to `[startSeconds, endSeconds]`, clamping straddling segments
    /// to the boundary and optionally shifting timestamps to start relative to `0.0`.
    public static func slicePhaseSegments(
        _ segments: [IntervalPhaseSegment],
        startSeconds: TimeInterval,
        endSeconds: TimeInterval? = nil,
        shiftToZero: Bool = false
    ) -> [IntervalPhaseSegment] {
        guard !segments.isEmpty else { return [] }
        if let endSeconds, endSeconds <= startSeconds {
            return []
        }

        let shift = shiftToZero ? startSeconds : 0.0
        var result: [IntervalPhaseSegment] = []

        for segment in segments {
            let clampedStart = max(segment.startSeconds, startSeconds)
            let upperLimit = endSeconds ?? segment.endSeconds
            let clampedEnd = min(segment.endSeconds, upperLimit)
            guard clampedEnd > clampedStart else { continue }

            result.append(
                IntervalPhaseSegment(
                    startSeconds: clampedStart - shift,
                    endSeconds: clampedEnd - shift,
                    kind: segment.kind,
                    avgPaceSecondsPerKm: segment.avgPaceSecondsPerKm,
                    avgCadenceSPM: segment.avgCadenceSPM,
                    avgHeartRateBPM: segment.avgHeartRateBPM
                )
            )
        }
        return result
    }

    // MARK: - Private Helpers

    private static func resolveAnchorDate(
        for buckets: [TelemetryBucket],
        workoutStart: Date?
    ) -> Date? {
        if let workoutStart {
            return workoutStart
        }
        return buckets.min(by: { $0.timestamp < $1.timestamp })?.timestamp
    }
}
