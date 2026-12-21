import Foundation

/// Finds the terminal a herdr session is shown in, for terminals this app cannot script.
///
/// herdr cannot say which macOS app hosts a session, but its client process can: the client runs in the
/// terminal, so walking the client's parent chain reaches the terminal app. Some terminals (Rex) run their
/// shells under a background server app, so the chain ends at a helper with no windows; ``ownerBundleIds(of:)``
/// gives the bundle ids to try for the app the user actually sees.
public enum HerdrClientProcess {
    /// Arguments for `/bin/ps` that list every process as `pid args`.
    public static let psArgs = ["-axww", "-o", "pid=,args="]

    /// Pids of the herdr clients attached to `session`, from `ps -axww -o pid=,args=` output.
    ///
    /// Client forms: bare `herdr` (the default session), `herdr --session <name>` (or `--session=<name>`) with
    /// other options, and `herdr session attach <name>`. Subcommands (`herdr server`, `herdr status`, ...) are
    /// not clients. `--remote` and `--machine` clients show another host's session, so they never match a
    /// local one even when the names agree.
    public static func clientPids(session: String, isDefault: Bool, psOutput: String) -> [Int32] {
        psOutput.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard fields.count >= 2, let pid = Int32(fields[0]),
                  (fields[1] as NSString).lastPathComponent == "herdr",
                  let attached = attachedSession(args: Array(fields.dropFirst(2)))
            else { return nil }
            return (attached.map { $0 == session } ?? isDefault) ? pid : nil
        }
    }

    /// `nil` when `args` is not a local client; `.some(nil)` for the default session.
    private static func attachedSession(args: [String]) -> String?? {
        if args.count >= 3, args[0] == "session", args[1] == "attach" { return .some(args[2]) }
        guard args.first.map({ $0.hasPrefix("-") }) ?? true else { return nil }
        if args.contains(where: { $0 == "--remote" || $0 == "--machine" || $0.hasPrefix("--remote=") || $0.hasPrefix("--machine=") }) {
            return nil
        }
        // Every argument but the session value is a flag: `herdr --session x agent list` runs a command.
        var session: String?
        var index = 0
        while index < args.count {
            let arg = args[index]
            if arg == "--session", index + 1 < args.count {
                session = args[index + 1]
                index += 2
                continue
            }
            if arg.hasPrefix("--session=") {
                session = String(arg.dropFirst("--session=".count))
            } else if !arg.hasPrefix("-") || arg == "--help" || arg == "-h" || arg == "--version" || arg == "-V" {
                return nil
            }
            index += 1
        }
        return .some(session)
    }

    /// `bundleId` first, then each shorter dot-prefix with at least three components, so a bare vendor id
    /// never matches: `com.superlogical.rex.server` gives `[com.superlogical.rex.server, com.superlogical.rex]`.
    /// The caller picks the first one that is a running regular (Dock) app.
    public static func ownerBundleIds(of bundleId: String) -> [String] {
        var parts = bundleId.split(separator: ".").map(String.init)
        var result: [String] = []
        while parts.count >= 3 {
            result.append(parts.joined(separator: "."))
            parts.removeLast()
        }
        return result.isEmpty ? [bundleId] : result
    }
}
