import Foundation

/// Reads the Rex terminal's CLI output to find the block that shows a given process.
///
/// Rex runs every shell under its own server, so raising the Rex app shows whichever tab was last in front.
/// To show a herdr session, the caller lists the blocks with their tabs (`rex window ls --json`), asks blocks
/// for their processes (`rex block call -b <id> process`) until one's foreground process is that session's
/// herdr client, and asks the Rex app to show its tab (`rex do -C <app client> session.select`). The app
/// accepts that only with Remote Control on in Rex's settings; `rex focus` alone moves the server's focus,
/// not the tab the app shows.
public enum RexBlocks {
    /// The Rex CLI, relative to the home directory. It is the Rex server's own executable.
    public static let cliPathInHome =
        "Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"

    /// One block and where it sits. A Rex window is a tab of the app's macOS window.
    public struct Block: Equatable, Sendable {
        public let session: String
        public let window: String
        public let block: String
        /// Whether the block is already the selected one inside its window, so `rex focus` can be skipped.
        public let isFocusedInWindow: Bool

        public init(session: String, window: String, block: String, isFocusedInWindow: Bool) {
            self.session = session
            self.window = window
            self.block = block
            self.isFocusedInWindow = isFocusedInWindow
        }
    }

    /// Every block from `rex window ls --json`, in listed order. Empty for anything unparseable.
    public static func blocks(windowListJSON: String) -> [Block] {
        guard let root = object(windowListJSON), let session = root["session_id"] as? String,
              let windows = root["windows"] as? [[String: Any]]
        else { return [] }
        return windows.flatMap { window -> [Block] in
            guard let windowId = window["window_id"] as? String else { return [] }
            let focused = window["focused_block_id"] as? String
            let layers = window["layers"] as? [[String: Any]] ?? []
            return layers.flatMap { ($0["blocks"] as? [[String: Any]]) ?? [] }.compactMap { block in
                guard let id = block["block_id"] as? String else { return nil }
                return Block(session: session, window: windowId, block: id, isFocusedInWindow: id == focused)
            }
        }
    }

    /// Whether `pid` runs in the block, from `rex block call process`: it is the foreground process, the
    /// block's direct child, or an ancestor of the foreground process (an agent running a tool).
    public static func shows(pid: Int32, processJSON: String) -> Bool {
        guard let root = object(processJSON) else { return false }
        let ancestors = (root["ancestors"] as? [Any]) ?? []
        let entries: [Any] = [root["foreground"], root["child"]].compactMap { $0 } + ancestors
        return entries.contains { entry in
            ((entry as? [String: Any])?["pid"] as? NSNumber)?.int32Value == pid
        }
    }

    /// The listed block with id `block`, if `rex window ls --json` still has it.
    public static func block(_ block: String, windowListJSON: String) -> Block? {
        blocks(windowListJSON: windowListJSON).first { $0.block == block }
    }

    /// The Rex macOS app's client id, from `rex client ls --json`: the one whose `info.kind` is `app`.
    public static func appClientId(clientsJSON: String) -> String? {
        guard let root = object(clientsJSON), let clients = root["clients"] as? [[String: Any]] else { return nil }
        return clients.first { ($0["info"] as? [String: Any])?["kind"] as? String == "app" }?["client_id"] as? String
    }

    private static func object(_ json: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
    }
}
