import Foundation

/// One step of "Esc is a back button"; the last step closes the notch.
public enum NotchBackStep: Sendable, Equatable {
    case exitSearch, reminders, cancelQuickAdd, closePane, toSystemPage, collapse
}

public enum NotchBack {
    /// First match wins. Reminders precede the card step because the reminders panel hides an open card.
    /// The `.reminders` step defers to `ReminderEscape` for back-to-page versus collapse.
    public static func next(
        searchMode: Bool, reminderOpen: Bool, quickAddOpen: Bool, paneExpanded: Bool, onHealthPage: Bool
    ) -> NotchBackStep {
        if searchMode { return .exitSearch }
        if reminderOpen { return .reminders }
        if quickAddOpen { return .cancelQuickAdd }
        if paneExpanded { return .closePane }
        if onHealthPage { return .toSystemPage }
        return .collapse
    }
}
