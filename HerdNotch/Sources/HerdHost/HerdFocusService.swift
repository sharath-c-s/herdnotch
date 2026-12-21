import AppKit
import Foundation
import HerdKit

/// What a click on a local agent did.
public enum HerdJumpOutcome: Sendable, Equatable {
    /// A jump was attempted. A tab that could not be selected still activates its app.
    case jumped
    /// ``HerdPreferences/jumpToAgentEnabled`` is off.
    case disabled
    /// Detection found no host and no fallback terminal is configured.
    case cannotLocate
}

/// Focuses an agent's pane in herdr and raises the terminal that hosts it.
///
/// This is what turns the panel from a dashboard into a switcher, and it is the reason the app reads
/// sessions rather than just counting them.
///
/// The sequence is three herdr calls in order, all verified against a live server:
/// `workspace.focus {workspace_id}`, then `tab.focus {tab_id}`, then `agent.focus {target}` where
/// `target` is the pane id. Each narrows the selection inside the previous one, so the order matters:
/// focusing the pane first and the workspace second would leave the wrong workspace showing.
///
/// Raising the terminal is separate from focusing the pane, because herdr moves its own cursor but
/// cannot bring another application forward. Which application that is cannot be derived from the
/// herdr API: `agent.list` reports an opaque `terminal_id` such as `term_657068fc62f8c2`, which
/// identifies a herdr-side terminal record, not a macOS bundle. The app is found instead from the parent
/// chain of the session's herdr client process; the `herdTerminalBundleId` override wins over it, and the
/// known-terminal list is the last fallback.
///
/// Local agents (`HerdAgent.source == .local`) have no herdr pane. ``focus(agent:in:)`` instead detects the
/// host (see ``AgentHostDetector``) and, unless ``HerdPreferences/jumpToAgentEnabled`` is off, selects the
/// iTerm2 or Terminal.app tab by tty, the tmux pane, or just activates the IDE or terminal app. It never
/// activates "some" terminal for an agent it cannot place.
///
/// Thread-safety: main-actor isolated, but the three herdr calls are blocking and therefore run on
/// ``queue``. Activation hops back to the main actor because `NSRunningApplication.activate()` is
/// main-thread-only.
@MainActor
public final class HerdFocusService {
    /// Bundle identifiers checked, in order, when no terminal is configured.
    ///
    /// Ordered by specificity rather than popularity: a user running both iTerm2 and Terminal.app is
    /// far more likely to be running herdr in iTerm2, and Terminal.app is often open incidentally.
    /// This list is only a default; ``HerdPreferences/terminalBundleId`` overrides it.
    private nonisolated static let knownTerminalBundleIds = [
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "org.alacritty",
        "dev.warp.Warp-Stable",
        "co.zeit.hyper",
        "com.apple.Terminal"
    ]

    /// Settings source, read at click time so a preference change needs no restart.
    private let preferences: HerdPreferences

    /// Serial queue owning the blocking herdr calls, separate from the poll queue so a click is not
    /// stuck behind an in-flight poll.
    private let queue = DispatchQueue(label: "com.herdnotch.focus", qos: .userInitiated)

    /// Reports the outcome of every cross-session terminal raise attempt, keyed by session name.
    ///
    /// `nil` by default, meaning nobody is listening. Exists so a future caller (the panel UI) can
    /// surface "nothing is attached to this session" instead of the click silently doing nothing; this
    /// type does not wire it to any UI itself. Always invoked on the main actor, since UI code is the
    /// only plausible consumer and everything else in this class already hops there for the same
    /// reason.
    var onFocusOutcome: (@Sendable (String, HerdTerminalRaiseOutcome) -> Void)?

    /// Reports what each click on a local agent did, on the main actor. The notch uses it to beep on
    /// ``HerdJumpOutcome/cannotLocate``.
    public var onJumpOutcome: ((HerdAgent, HerdJumpOutcome) -> Void)?

    /// Creates the service.
    ///
    /// - Parameter preferences: Provides the terminal bundle identifier override.
    public init(preferences: HerdPreferences) {
        self.preferences = preferences
    }

    /// Focuses one agent and raises its terminal.
    ///
    /// Returns immediately; the work happens on ``queue``. Errors are logged to standard error rather
    /// than surfaced in the UI: the only actionable failures are "the session just stopped" and "that
    /// pane just closed", and both are already visible in the next poll, one second later.
    ///
    /// - Parameters:
    ///   - agent: The agent to focus. Its `workspaceId`, `tabId` and `paneId` drive the three calls.
    ///   - session: The owning session, which supplies the socket path. A stopped session is ignored,
    ///     since there is nothing listening to focus.
    public func focus(agent: HerdAgent, in session: HerdSession) {
        if agent.source == .local {
            jump(to: agent)
            return
        }
        run(
            steps: [
                ("workspace.focus", ["workspace_id": .string(agent.workspaceId)]),
                ("tab.focus", ["tab_id": .string(agent.tabId)]),
                ("agent.focus", ["target": .string(agent.paneId)])
            ],
            describing: agent.paneId,
            in: session
        )
    }

    /// Focuses a whole workspace and raises its terminal.
    ///
    /// The first step of ``focus(agent:in:)`` on its own. Whichever tab and pane the workspace was last
    /// on stays selected, which is the right answer: the user asked for the workspace, not for a
    /// particular pane inside it, so overriding herdr's own memory of where they were would be a
    /// second, unasked-for decision.
    ///
    /// - Parameters:
    ///   - workspace: The workspace to focus.
    ///   - session: The owning session, which supplies the socket path.
    public func focus(workspace: HerdWorkspace, in session: HerdSession) {
        run(
            steps: [("workspace.focus", ["workspace_id": .string(workspace.workspaceId)])],
            describing: workspace.workspaceId,
            in: session
        )
    }

    /// Focuses a session and raises its terminal.
    ///
    /// herdr has no `session.focus`, because a session is a whole server rather than a thing inside
    /// one. The nearest true equivalent is to focus whichever of its workspaces herdr already reports
    /// as focused, which leaves the session exactly as the user left it and merely brings it forward.
    /// The first workspace is the fallback for a session herdr has not marked, and a session with no
    /// workspaces at all is a running server with nothing in it, where only the terminal raise is
    /// meaningful.
    ///
    /// - Parameter session: The session to focus.
    public func focus(session: HerdSession) {
        let target = session.workspaces.first(where: \.focused) ?? session.workspaces.first
        guard let target else {
            guard session.running, !session.isRemote else { return }
            let configured = preferences.terminalBundleId
            let name = session.name
            let isDefault = session.isDefault
            queue.async {
                guard let bundleId = Self.terminal(configured: configured, session: name, isDefault: isDefault)?.bundleId
                else { return }
                Task { @MainActor in Self.activate(bundleId: bundleId) }
            }
            return
        }
        focus(workspace: target, in: session)
    }

    /// Sends an ordered list of herdr calls, then raises the terminal if every one of them succeeded.
    ///
    /// The order is never reordered or parallelised: each call narrows the selection inside the
    /// previous one, so focusing the pane before its workspace would leave the wrong workspace showing.
    /// A failure stops the sequence rather than pressing on, because the later calls address things
    /// inside the thing that just failed.
    ///
    /// Raising the terminal is now two-tiered. ``HerdTerminalWindowLocator`` is tried first, since it
    /// can bring forward the exact window attached to this session rather than just the application;
    /// only when it does not manage that (unsupported terminal, nothing attached, or AppleScript itself
    /// unavailable) does this fall back to the old behaviour of activating the application by bundle
    /// identifier, which is at least never wrong about *which app*, only sometimes wrong about *which
    /// window*. Both the locator work and the fallback activation run off the main actor: the locator
    /// because AppleScript can block for up to 2 seconds per attempt and an Automation permission
    /// prompt can block far longer than that, and the fallback only hops to the main actor for the
    /// instant that `NSRunningApplication.activate()` requires.
    ///
    /// - Parameters:
    ///   - steps: Method name and parameters, in the order they must be sent.
    ///   - subject: What is being focused, used only in the failure log line.
    ///   - session: The owning session. A stopped one is ignored, since nothing is listening.
    private func run(
        steps: [(String, [String: HerdrParam])],
        describing subject: String,
        in session: HerdSession
    ) {
        // The synthetic local session has no socket: there is no herdr to call.
        guard session.running, !session.socketPath.isEmpty else { return }
        let socketPath = session.socketPath
        let sessionName = session.name
        // No terminal is raised for a session reached through a forwarded socket. The herdr calls are still
        // worth sending, because they move the selection on the remote machine and it will be waiting when
        // the user gets there, but the window hosting that session is on another host: every local terminal
        // this app could raise is showing something else, so raising one would be actively misleading in
        // the same way the pre-attachment-probe build was. The panel marks these sessions `remote`, which is
        // where the user finds out why nothing came forward.
        let isRemote = session.isRemote
        let isDefault = session.isDefault
        let configured = preferences.terminalBundleId
        let reportOutcome = onFocusOutcome

        queue.async {
            // Find the terminal (and show the session's Rex tab) while herdr focuses the pane: each side waits
            // on subprocesses or a socket, and neither needs the other's result.
            let found = Self.FoundTerminal()
            let group = DispatchGroup()
            if !isRemote {
                DispatchQueue.global(qos: .userInitiated).async(group: group) {
                    guard let terminal = Self.terminal(configured: configured, session: sessionName, isDefault: isDefault)
                    else { return }
                    found.set(terminal)
                    if terminal.bundleId.hasPrefix(Self.rexBundlePrefix), let clientPid = terminal.clientPid {
                        Self.showRexTab(showing: clientPid)
                    }
                }
            }
            let client = HerdrClient(socketPath: socketPath)
            for (method, params) in steps {
                do {
                    _ = try client.call(method, params: params)
                } catch {
                    FileHandle.standardError.write(
                        Data("herd: \(method) for \(subject) failed: \(error)\n".utf8)
                    )
                    // Let the side work finish first, so a quick second click cannot race it.
                    _ = group.wait(timeout: .now() + Self.jumpDeadline)
                    return
                }
            }
            // A slow Rex server must not hold the click: activate with whatever is known by the deadline.
            _ = group.wait(timeout: .now() + Self.jumpDeadline)
            guard let terminal = found.get() else { return }
            let bundleId = terminal.bundleId

            let locator = HerdTerminalWindowLocator()
            var raised = false
            do {
                let outcome = try locator.raise(sessionName: sessionName, socketPath: socketPath, bundleId: bundleId)
                if let reportOutcome {
                    Task { @MainActor in reportOutcome(sessionName, outcome) }
                }
                if case .raised = outcome {
                    raised = true
                }
            } catch {
                FileHandle.standardError.write(
                    Data("herd: cross-session raise for \(sessionName) failed: \(error)\n".utf8)
                )
            }

            guard !raised else { return }
            Task { @MainActor in Self.activate(bundleId: bundleId) }
        }
    }

    /// Brings a local agent's host forward. Detection and the tmux and AppleScript steps run on ``queue``;
    /// only the final activation hops back to the main actor.
    private func jump(to agent: HerdAgent) {
        guard preferences.jumpToAgentEnabled else {
            onJumpOutcome?(agent, .disabled)
            return
        }
        let fallback = preferences.terminalBundleId
        queue.async { [weak self] in
            let host = AgentHostDetector().detect(agent)
            let plan = AgentJumpPlan.plan(for: host, fallbackBundleId: fallback)
            let (outcome, activation) = Self.execute(plan)
            Task { @MainActor in
                switch activation {
                case .pid(let pid): NSRunningApplication(processIdentifier: pid)?.activate()
                case .bundle(let id): Self.activate(bundleId: id)
                case nil: break
                }
                self?.onJumpOutcome?(agent, outcome)
            }
        }
    }

    private enum Activation: Sendable {
        case pid(Int32)
        case bundle(String)
    }

    /// Runs the parts of a plan that can run off the main actor and says what is left to activate.
    private nonisolated static func execute(_ plan: AgentJumpPlan) -> (HerdJumpOutcome, Activation?) {
        switch plan {
        case .cannotLocate:
            return (.cannotLocate, nil)
        case .activate(let pid):
            return (.jumped, .pid(pid))
        case .activateBundle(let id):
            return (.jumped, .bundle(id))
        case .terminalTab(let bundleId, let tty):
            let outcome = HerdTerminalWindowLocator().raise(tty: tty, bundleId: bundleId)
            if case .raised = outcome { return (.jumped, nil) }
            FileHandle.standardError.write(Data("herd: tty raise \(tty): \(outcome)\n".utf8))
            return (.jumped, .bundle(bundleId))
        case .tmuxPane(let paneTty):
            return jumpTmux(paneTty: paneTty)
        }
    }

    /// Selects the pane in tmux, then raises the terminal the attached client runs in.
    private nonisolated static func jumpTmux(paneTty: String) -> (HerdJumpOutcome, Activation?) {
        guard let tmux = tmuxPath(),
              let panes = run(tmux, TmuxJump.listPanesArgs),
              let pane = TmuxJump.findPane(tty: paneTty, in: panes)
        else { return (.cannotLocate, nil) }
        let client = run(tmux, TmuxJump.listClientsArgs).flatMap { TmuxJump.pickClient(for: pane.session, in: $0) }
        for command in TmuxJump.selectCommands(pane: pane, client: client) { _ = run(tmux, command) }
        guard let client else { return (.jumped, nil) }
        // The client's own chain ends at the outer terminal (the server's does not: it is a daemon).
        let outer = AgentHostDetector().resolver.resolve(
            pid: client.pid, tty: client.tty, cwd: "", detectMultiplexers: false)
        switch AgentJumpPlan.plan(for: outer, fallbackBundleId: nil) {
        case .terminalTab(let bundleId, let tty):
            if case .raised = HerdTerminalWindowLocator().raise(tty: tty, bundleId: bundleId) { return (.jumped, nil) }
            return (.jumped, .bundle(bundleId))
        case .activate(let pid): return (.jumped, .pid(pid))
        default: return (.jumped, nil)
        }
    }

    private nonisolated static func tmuxPath() -> String? {
        ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs `executable` with an argv array and returns stdout, or `nil` on a non-zero exit, a launch
    /// failure or a 2 second timeout. Never a shell.
    private nonisolated static func run(_ executable: String, _ arguments: [String]) -> String? {
        guard let output = try? BlockingProcess.run(executable, arguments, timeout: 2), output.succeeded else { return nil }
        return output.stdout
    }

    /// The terminal to raise, and the session's herdr client in it when that is how it was found.
    private struct Terminal: Sendable {
        let bundleId: String
        let clientPid: Int32?
    }

    /// The terminal to raise: the configured override, else the app showing the session, else the first
    /// known terminal that is running. Blocking (runs `ps`): call on ``queue``.
    ///
    /// - Returns: `nil` when nothing recognisable is running, in which case the pane is still focused
    ///   inside herdr and only the app raise is skipped.
    private nonisolated static func terminal(configured: String?, session: String, isDefault: Bool) -> Terminal? {
        if let configured { return Terminal(bundleId: configured, clientPid: nil) }
        if let attached = attachedTerminal(session: session, isDefault: isDefault) { return attached }
        return runningKnownTerminalBundleId().map { Terminal(bundleId: $0, clientPid: nil) }
    }

    private nonisolated static func runningKnownTerminalBundleId() -> String? {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return knownTerminalBundleIds.first(where: running.contains)
    }

    /// The app showing `session`, found from its herdr client's parent chain, so any terminal works without
    /// a setting. `nil` when no client is attached locally or its chain reaches no app.
    private nonisolated static func attachedTerminal(session: String, isDefault: Bool) -> Terminal? {
        guard let ps = run("/bin/ps", HerdrClientProcess.psArgs) else { return nil }
        let resolver = AgentHostDetector().resolver
        for pid in HerdrClientProcess.clientPids(session: session, isDefault: isDefault, psOutput: ps) {
            if case .app(let bundleId, _) = resolver.resolve(pid: pid, tty: nil, cwd: "", detectMultiplexers: false) {
                return Terminal(bundleId: bundleId, clientPid: pid)
            }
        }
        return nil
    }

    private nonisolated static let rexBundlePrefix = "com.superlogical.rex"
    private nonisolated static let jumpDeadline: TimeInterval = 0.8

    /// Hands the terminal found on the side queue back to ``queue``. `DispatchGroup.wait` orders the write
    /// before the read; the lock keeps it sound if that ever changes.
    private final class FoundTerminal: @unchecked Sendable {
        private let lock = NSLock()
        private var terminal: Terminal?
        func set(_ value: Terminal) { lock.withLock { terminal = value } }
        func get() -> Terminal? { lock.withLock { terminal } }
    }

    /// The Rex tab last found for each herdr client pid, and the Rex app's client id. Checked before use
    /// (one `process` call) and dropped when wrong, so a stale entry costs one extra lookup, never a wrong
    /// tab. Jumps can overlap, hence the lock.
    private final class RexCache: @unchecked Sendable {
        private let lock = NSLock()
        private var tabs: [Int32: RexBlocks.Block] = [:]
        private var appClient: String?
        private var refusedUntil = Date.distantPast
        /// Rex refuses `session.select` while its Remote Control setting is off. Remembering that for a
        /// minute keeps each click from paying the failing calls again.
        var isRefusing: Bool { lock.withLock { Date() < refusedUntil } }
        func markRefused() { lock.withLock { refusedUntil = Date().addingTimeInterval(60) } }
        func tab(for pid: Int32) -> RexBlocks.Block? { lock.withLock { tabs[pid] } }
        func setTab(_ block: RexBlocks.Block?, for pid: Int32) { lock.withLock { tabs[pid] = block } }
        func client() -> String? { lock.withLock { appClient } }
        func setClient(_ id: String?) { lock.withLock { appClient = id } }
    }

    private nonisolated static let rexCache = RexCache()

    /// Shows the Rex tab whose block runs `clientPid`, so activating Rex shows that session rather than
    /// whichever tab was last in front. `--autostart=false` keeps a missing server from being started.
    /// Blocking: call off the main actor.
    private nonisolated static func showRexTab(showing clientPid: Int32) {
        let rex = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(RexBlocks.cliPathInHome).path
        guard FileManager.default.isExecutableFile(atPath: rex) else { return }
        @Sendable func process(_ block: String) -> String? {
            run(rex, ["block", "call", "-b", block, "process", "--autostart=false"])
        }

        // Fast path: the tab found last time, if its block still runs this client. The user may have moved
        // to another split since, so the block is focused again.
        if let cached = rexCache.tab(for: clientPid) {
            if process(cached.block).map({ RexBlocks.shows(pid: clientPid, processJSON: $0) }) == true {
                _ = run(rex, ["focus", cached.block, "--autostart=false"])
                _ = selectRexTab(cached, rex: rex)
                return
            }
            rexCache.setTab(nil, for: clientPid)
        }

        guard let list = run(rex, ["window", "ls", "--json", "--autostart=false"]) else { return }
        let blocks = RexBlocks.blocks(windowListJSON: list)
        // Ask every block at once: each call is a separate ~45 ms process.
        let matches = MatchSet()
        DispatchQueue.concurrentPerform(iterations: blocks.count) { index in
            if process(blocks[index].block).map({ RexBlocks.shows(pid: clientPid, processJSON: $0) }) == true {
                matches.insert(index)
            }
        }
        guard let index = matches.first() else { return }
        let match = blocks[index]
        rexCache.setTab(match, for: clientPid)
        // Selects the block inside its tab when the tab is split and another block holds focus.
        if !match.isFocusedInWindow { _ = run(rex, ["focus", match.block, "--autostart=false"]) }
        _ = selectRexTab(match, rex: rex)
    }

    /// Asks the Rex app to show `block`'s tab. Refused while Rex's Remote Control setting is off. A cached
    /// app client id that fails is refreshed once, since it changes when Rex restarts.
    private nonisolated static func selectRexTab(_ block: RexBlocks.Block, rex: String) -> Bool {
        guard !rexCache.isRefusing else { return false }
        for _ in 0..<2 {
            let app = rexCache.client() ?? run(rex, ["client", "ls", "--json", "--autostart=false"])
                .flatMap { RexBlocks.appClientId(clientsJSON: $0) }
            guard let app else { return false }
            rexCache.setClient(app)
            if run(rex, ["do", "-C", app, "session.select", "session_id=" + block.session,
                         "window_id=" + block.window, "--autostart=false"]) != nil {
                return true
            }
            rexCache.setClient(nil)
        }
        rexCache.markRefused()
        return false
    }

    /// Indices collected from `concurrentPerform`; the lowest wins so the result does not depend on timing.
    private final class MatchSet: @unchecked Sendable {
        private let lock = NSLock()
        private var indices: Set<Int> = []
        func insert(_ index: Int) { _ = lock.withLock { indices.insert(index) } }
        func first() -> Int? { lock.withLock { indices.min() } }
    }

    /// Brings the given application forward.
    ///
    /// Iterates every instance rather than taking the first, because a terminal can legitimately have
    /// several processes and only one of them owns the herdr window; activating all of them raises the
    /// right one and costs nothing.
    ///
    /// - Parameter bundleId: Bundle identifier of the application to raise.
    private static func activate(bundleId: String) {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleId) {
            app.activate()
        }
    }
}
