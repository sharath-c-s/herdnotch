import AppKit
import Foundation
import HerdKit

/// Finds which terminal or IDE hosts a local agent. Runs at click time only, so the process walk and the
/// `NSRunningApplication` lookups never touch the poll path. Spawns no subprocess.
struct AgentHostDetector {
    let resolver: AgentHostResolver

    init() {
        resolver = AgentHostResolver { pid, appPath in
            let wanted = URL(fileURLWithPath: appPath).resolvingSymlinksInPath().path
            func matches(_ app: NSRunningApplication) -> Bool {
                app.bundleURL?.resolvingSymlinksInPath().path == wanted
            }
            // The process may be a helper inside the bundle, so fall back to scanning by bundle path.
            let app = NSRunningApplication(processIdentifier: pid).flatMap { matches($0) ? $0 : nil }
                ?? NSWorkspace.shared.runningApplications.first(where: matches)
            if let app, app.activationPolicy == .regular, let bundleId = app.bundleIdentifier {
                return (bundleId, app.processIdentifier)
            }
            // A helper with no windows, or a process LaunchServices does not track at all (Rex runs its
            // shells under `Rex Server.app`, which `NSRunningApplication` cannot see): raise the regular app
            // that owns its bundle id instead.
            if let helperId = app?.bundleIdentifier ?? Bundle(path: appPath)?.bundleIdentifier,
               let owner = Self.regularOwner(of: helperId), let ownerId = owner.bundleIdentifier {
                return (ownerId, owner.processIdentifier)
            }
            // Background-only helpers cannot be raised, so let the walk continue to a real ancestor.
            guard let app, app.activationPolicy != .prohibited, let bundleId = app.bundleIdentifier else { return nil }
            return (bundleId, app.processIdentifier)
        }
    }

    /// The running regular (Dock) app whose bundle id is `bundleId` or a dot-prefix of it
    /// (`com.superlogical.rex.server` is owned by `com.superlogical.rex`).
    static func regularOwner(of bundleId: String) -> NSRunningApplication? {
        for id in HerdrClientProcess.ownerBundleIds(of: bundleId) {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .first(where: { $0.activationPolicy == .regular }) {
                return app
            }
        }
        return nil
    }

    func detect(_ agent: HerdAgent) -> AgentHost {
        resolver.resolve(pid: agent.pid, tty: agent.tty, cwd: agent.cwd)
    }
}
