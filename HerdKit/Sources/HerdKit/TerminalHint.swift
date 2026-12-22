import Foundation

/// A terminal tab that a terminal's own CLI can show.
public enum TerminalTab: Equatable, Sendable {
    /// An Orca terminal, shown with `orca terminal switch --terminal <handle>`.
    case orca(handle: String)
    /// A Rex block, shown by selecting its window in the Rex app.
    case rex(block: String)
}

/// Reads where a process lives from the environment its terminal gave it.
///
/// Terminals put their own identifiers in every shell's environment, and children inherit them. The values
/// are hints, never proof: a process started in one terminal and later reached another way (tmux attached
/// from elsewhere, a herdr pane, ssh) still carries the first terminal's values. So the caller reads the
/// environment of the process that is attached to the terminal now (the agent itself, or the tmux or herdr
/// client), and a tab hint counts only when it belongs to the app the parent chain already found.
public enum TerminalHint {
    public static let orcaBundleId = "com.stablyai.orca"
    public static let rexBundlePrefix = "com.superlogical.rex"

    /// The bundle id of the app that launched the terminal session (`__CFBundleIdentifier`, set by
    /// LaunchServices). Used only when the parent chain reaches no app, and then only to raise that app:
    /// with nothing confirming where the process is shown now, no tab is switched.
    public static func bundleId(environment: [String: String]) -> String? {
        environment["__CFBundleIdentifier"].flatMap { isBundleId($0) ? $0 : nil }
    }

    /// The tab to show, when the environment names one in `appBundleId`'s terminal.
    public static func tab(environment: [String: String], appBundleId: String) -> TerminalTab? {
        if appBundleId == orcaBundleId, let handle = environment["ORCA_TERMINAL_HANDLE"],
           matches(handle, prefix: "term_") {
            return .orca(handle: handle)
        }
        if appBundleId.hasPrefix(rexBundlePrefix), let block = environment["REX_BLOCK"],
           matches(block, prefix: "block:") {
            return .rex(block: block)
        }
        return nil
    }

    /// Whether `orca terminal switch --json` output reports success.
    public static func orcaSwitchSucceeded(json: String) -> Bool {
        let root = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
        return root?["ok"] as? Bool == true
    }

    /// Ids are passed as one argv element (no shell), but a malformed value is still refused so it can never
    /// read as a flag or name some other target.
    private static func matches(_ value: String, prefix: String) -> Bool {
        let id = value.dropFirst(prefix.count)
        return value.hasPrefix(prefix) && (1...80).contains(id.count)
            && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    private static func isBundleId(_ value: String) -> Bool {
        (3...200).contains(value.count) && value.contains(".")
            && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
    }
}
