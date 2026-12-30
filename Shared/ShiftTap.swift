#if os(macOS)
import AppKit

/// Only events already sent to the current input method or practice window.
/// Some clients repeat flagsChanged, report a zero keycode, or coalesce the
/// release into the next ordinary key. One physical press can toggle once.
struct ShiftTap {
    private var down: (side: Int?, time: TimeInterval)?
    private var held = false
    private let blockers: NSEvent.ModifierFlags = [.control, .command, .option, .function]
    private static let maximum = 0.6

    mutating func reset() { down = nil; held = false }

    private func matches(_ side:Int?, at t:TimeInterval) -> Bool {
        guard let down, t >= down.time, t - down.time <= Self.maximum else { return false }
        return side == nil || down.side == nil || side == down.side
    }

    mutating func changed(code:Int, flags:NSEvent.ModifierFlags, time:TimeInterval) -> Bool {
        let shift = flags.contains(.shift)
        let side: Int? = (code == 56 || code == 60) ? code : nil
        let missingCode = code == 0 || code == 65535 || code < 0
        guard (side != nil || missingCode), flags.intersection(blockers).isEmpty else {
            down = nil
            held = shift
            return false
        }
        if shift {
            if !held { down = (side,time) }
            else if let side, let previous = down?.side, side != previous { down = nil }
            held = true
            return false
        }
        defer { reset() }
        return held && matches(side,at:time)
    }

    /// A key pressed with Shift always wins (capital letters, punctuation,
    /// Shift-Space). Do not reinterpret the later release as another tap.
    mutating func beforeKey(flags:NSEvent.ModifierFlags,time:TimeInterval) -> Bool {
        let release = held && !flags.contains(.shift) &&
            flags.intersection(blockers).isEmpty && matches(nil,at:time)
        held = flags.contains(.shift)
        down = nil
        return release
    }
}
#endif
