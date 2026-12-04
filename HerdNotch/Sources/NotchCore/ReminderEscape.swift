import Foundation

/// What Escape does inside the reminders view, in priority order.
public enum ReminderEscape: Sendable, Equatable {
    case clearText
    case blurField
    case backToPage
    case collapse

    /// A non-empty draft is cleared first; in list mode an empty field then gives focus back to the list
    /// (so keyboard nav resumes); otherwise Escape goes back to the page it came from, else collapses.
    public static func action(text: String, returnsToPage: Bool, inListMode: Bool = false) -> ReminderEscape {
        if !text.isEmpty { return .clearText }
        if inListMode { return .blurField }
        return returnsToPage ? .backToPage : .collapse
    }
}
