import Darwin
import Testing
@testable import HerdKit

@Suite struct ProcEnvironmentTests {
    /// A `KERN_PROCARGS2` buffer: little-endian argc, exec path, NUL padding, argv, then the environment.
    private func buffer(args: [String], env: [String], tail: [UInt8] = [0, 0]) -> [UInt8] {
        var bytes: [UInt8] = [UInt8(args.count), 0, 0, 0]
        bytes += Array("/usr/local/bin/claude".utf8) + [0, 0, 0, 0]
        for s in args + env { bytes += Array(s.utf8) + [0] }
        return bytes + tail
    }

    @Test func environmentFollowsTheArguments() {
        let bytes = buffer(args: ["claude", "--resume"], env: ["TERM_PROGRAM=Orca", "ORCA_TERMINAL_HANDLE=term_abc", "EMPTY="])
        let env = DarwinProcessInspector.parseProcEnvironment(bytes)
        #expect(env?["TERM_PROGRAM"] == "Orca")
        #expect(env?["ORCA_TERMINAL_HANDLE"] == "term_abc")
        #expect(env?["EMPTY"] == "")
        #expect(env?["claude"] == nil)
        #expect(env?["--resume"] == nil)
    }

    @Test func valuesMayContainEqualsAndFirstKeyWins() {
        let env = DarwinProcessInspector.parseProcEnvironment(buffer(args: ["x"], env: ["A=b=c", "A=second", "=nokey", "junk"]))
        #expect(env == ["A": "b=c"])
    }

    @Test func noEnvironmentIsEmptyNotNil() {
        #expect(DarwinProcessInspector.parseProcEnvironment(buffer(args: ["x"], env: [])) == [:])
        #expect(DarwinProcessInspector.parseProcEnvironment([1, 0]) == nil)
    }

    @Test func liveProcessReadsItsOwnEnvironment() {
        let env = DarwinProcessInspector().environment(of: getpid())
        #expect(env?["HOME"] != nil)
    }
}
