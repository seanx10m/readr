import Foundation

/// A sleep timer for a read: stop after some minutes, or when this read ends.
/// Pure logic, so the panel only wires a clock to it.
enum SleepTimer: Equatable, CaseIterable {
    case off
    case minutes(Int)
    case endOfRead

    static let allCases: [SleepTimer] = [.off, .minutes(5), .minutes(15), .minutes(30), .endOfRead]

    var label: String {
        switch self {
        case .off: "Off"
        case let .minutes(m): "\(m) minutes"
        case .endOfRead: "End of this read"
        }
    }

    /// When a timer picked at `now` runs out. `nil` for off and end-of-read: no clock involved.
    func deadline(from now: Date) -> Date? {
        guard case let .minutes(m) = self, m > 0 else { return nil }
        return now.addingTimeInterval(TimeInterval(m) * 60)
    }

    /// The clock has reached the deadline.
    static func isExpired(deadline: Date?, now: Date) -> Bool {
        deadline.map { now >= $0 } ?? false
    }

    /// Seconds left, never negative; `nil` without a deadline.
    static func remaining(deadline: Date?, now: Date) -> TimeInterval? {
        deadline.map { max(0, $0.timeIntervalSince(now)) }
    }

    /// "12 min left", "45 s left".
    static func remainingLabel(_ seconds: TimeInterval) -> String {
        seconds >= 60 ? "\(Int((seconds / 60).rounded(.up))) min left" : "\(Int(seconds.rounded(.up))) s left"
    }

    /// A finished read closes at once instead of lingering, when the timer is "end of this read".
    var closesWhenReadEnds: Bool { self == .endOfRead }
}
