import Foundation

/// The snooze durations offered in the reminders list, in picker order.
public enum SnoozeOption: CaseIterable, Sendable, Equatable {
    case m15, m30, h1, h2, h3

    public var label: String {
        switch self {
        case .m15: "15m"
        case .m30: "30m"
        case .h1: "1h"
        case .h2: "2h"
        case .h3: "3h"
        }
    }

    private var minutes: Int {
        switch self {
        case .m15: 15
        case .m30: 30
        case .h1: 60
        case .h2: 120
        case .h3: 180
        }
    }

    /// `now` plus this duration with the seconds dropped, so the due time and its alarm land on a minute.
    public func due(from now: Date, calendar: Calendar = .current) -> Date {
        let target = now.addingTimeInterval(Double(minutes) * 60)
        return calendar.dateInterval(of: .minute, for: target)?.start ?? target
    }
}

public enum ReminderNavKey: Sendable, Equatable {
    case up, down, left, right, enter, escape
}

/// What a raw keyDown means to the reminders list.
public enum ReminderKeyMapping: Sendable, Equatable {
    case key(ReminderNavKey)
    /// A held Return/Enter/Esc: swallowed so it cannot open-and-confirm or collapse the panel.
    case consumeRepeat
    case passThrough
}

extension ReminderNavKey {
    /// Maps `NSEvent.keyCode` (126/125/123/124 arrows, 36/76 Return/Enter, 53 Esc); ⌘/⌥/⌃ always pass through.
    public static func from(keyCode: UInt16, isRepeat: Bool, hasCommandOptionControl: Bool) -> ReminderKeyMapping {
        if hasCommandOptionControl { return .passThrough }
        let key: ReminderNavKey
        switch keyCode {
        case 126: key = .up
        case 125: key = .down
        case 123: key = .left
        case 124: key = .right
        case 36, 76: key = .enter
        case 53: key = .escape
        default: return .passThrough
        }
        return isRepeat && (key == .enter || key == .escape) ? .consumeRepeat : .key(key)
    }
}

public enum ReminderNavEffect: Sendable, Equatable {
    case consumed
    case snooze(id: String, option: SnoozeOption)
    /// Escape with no picker open: the caller's existing Escape path runs.
    case passThrough
}

/// Keyboard highlight and snooze picker for the reminders list. Selection is tracked by reminder id so a
/// re-sorted list keeps the ring on the same reminder.
public struct ReminderKeyNavState: Equatable, Sendable {
    public var selectedID: String?
    public var picking: Bool
    public var option: SnoozeOption

    public init(selectedID: String? = nil, picking: Bool = false, option: SnoozeOption = .h1) {
        self.selectedID = selectedID
        self.picking = picking
        self.option = option
    }

    public mutating func handle(_ key: ReminderNavKey, ids: [String]) -> ReminderNavEffect {
        guard let current = selectedID.flatMap(ids.firstIndex(of:)) else {
            // Missing or stale selection: any key lands the ring on the first row.
            selectedID = ids.first
            picking = false
            return key == .escape ? .passThrough : .consumed
        }
        if picking {
            switch key {
            case .left, .right:
                let all = SnoozeOption.allCases
                let index = all.firstIndex(of: option) ?? 0
                option = all[min(max(index + (key == .right ? 1 : -1), 0), all.count - 1)]
            case .up, .down:
                break
            case .enter:
                picking = false
                return .snooze(id: ids[current], option: option)
            case .escape:
                picking = false
            }
            return .consumed
        }
        switch key {
        case .up: selectedID = ids[max(current - 1, 0)]
        case .down: selectedID = ids[min(current + 1, ids.count - 1)]
        case .left, .right: break
        case .enter:
            picking = true
            option = .h1
        case .escape: return .passThrough
        }
        return .consumed
    }

    /// Keeps the selection on the same id after `ids` changed; a vanished id closes the picker and takes
    /// the row now at its old position (or the last).
    public mutating func reconcile(ids: [String], previousIDs: [String]) {
        guard let id = selectedID else {
            selectedID = ids.first
            return
        }
        if ids.contains(id) { return }
        picking = false
        let old = previousIDs.firstIndex(of: id) ?? 0
        selectedID = ids.isEmpty ? nil : ids[min(old, ids.count - 1)]
    }
}
