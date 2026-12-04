import AppKit
import Foundation
import NotchCore

/// Keyboard state for one display's reminders list, driven from `NotchPanel.sendEvent(_:)`.
///
/// Same reason as ``SearchKeyNav``: only the panel's `sendEvent` sees arrows before a focused field editor
/// does. One instance per display, never shared, so two open panels cannot steer each other.
@MainActor
final class ReminderKeyNavModel: ObservableObject {
    @Published var state = ReminderKeyNavState()

    /// Ids of the rows currently shown, pushed by `RemindersPanelView`.
    var ids: [String] = []

    /// Set only by `RemindersPanelView`. Going inactive resets ``state``: a picker never survives it.
    var isActive = false {
        didSet { if !isActive { state = ReminderKeyNavState() } }
    }

    var onSnooze: ((String, SnoozeOption) -> Void)?

    /// Returns `true` when the event was consumed; the caller (`NotchPanel.sendEvent`) checks `isActive`.
    func handle(_ event: NSEvent) -> Bool {
        let mapping = ReminderNavKey.from(
            keyCode: event.keyCode, isRepeat: event.isARepeat,
            hasCommandOptionControl: !event.modifierFlags.isDisjoint(with: [.command, .option, .control]))
        let key: ReminderNavKey
        switch mapping {
        case .passThrough: return false
        case .consumeRepeat: return true
        case .key(let mapped): key = mapped
        }
        switch state.handle(key, ids: ids) {
        case .consumed: return true
        case .passThrough: return false
        case .snooze(let id, let option):
            onSnooze?(id, option)
            return true
        }
    }
}
