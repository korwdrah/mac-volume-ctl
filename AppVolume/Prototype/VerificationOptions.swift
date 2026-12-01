import Foundation

/// Launch arguments that turn the prototype into a scripted verification run.
struct VerificationOptions: Equatable {
    let pid: pid_t
    let gain: Float
    let stopAfter: TimeInterval?

    /// Parses `--pid N [--gain G] [--stop-after S]` from `arguments`.
    /// Returns nil when the PID is missing or a value is out of range.
    static func parse(_ arguments: [String]) -> VerificationOptions? {
        var values: [String: String] = [:]
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            guard argument.hasPrefix("--") else { continue }
            values[argument] = iterator.next()
        }

        guard let pidText = values["--pid"], let pid = pid_t(pidText), pid > 0 else { return nil }

        var gain: Float = 1
        if let gainText = values["--gain"] {
            guard let value = Float(gainText), value.isFinite, (0...1).contains(value) else { return nil }
            gain = value
        }

        var stopAfter: TimeInterval?
        if let stopText = values["--stop-after"] {
            guard let value = TimeInterval(stopText), value.isFinite, value >= 0 else { return nil }
            stopAfter = value
        }

        return VerificationOptions(pid: pid, gain: gain, stopAfter: stopAfter)
    }
}
