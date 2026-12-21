import Testing
@testable import HerdKit

@Suite struct HerdrClientProcessTests {
    private let ps = """
      54314 /Users/me/.local/bin/herdr server
      54313 herdr --session default
      69167 herdr --session hail_mary
      70001 /opt/homebrew/bin/herdr --session=oncall_1
      70002 herdr
      70003 /bin/zsh -c herdr --session default
      70004 herdr-helper --session default
      70005 herdr status client
      70006 herdr session attach hail_mary
      70007 herdr --remote devbox --session default
      70008 herdr api snapshot
      70009 herdr --session=work --no-splash
      70010 herdr --session hail_mary agent list
      70011 herdr --session hail_mary --help
    """

    @Test func namedSessionMatchesOnlyItsClient() {
        #expect(HerdrClientProcess.clientPids(session: "hail_mary", isDefault: false, psOutput: ps) == [69167, 70006])
    }

    @Test func equalsFormIsRecognised() {
        #expect(HerdrClientProcess.clientPids(session: "oncall_1", isDefault: false, psOutput: ps) == [70001])
    }

    @Test func defaultSessionAlsoMatchesBareClient() {
        #expect(HerdrClientProcess.clientPids(session: "default", isDefault: true, psOutput: ps) == [54313, 70002])
    }

    @Test func bareClientIsNotANonDefaultSession() {
        #expect(HerdrClientProcess.clientPids(session: "other", isDefault: false, psOutput: ps).isEmpty)
    }

    @Test func serverShellsAndLookalikesAreSkipped() {
        let pids = HerdrClientProcess.clientPids(session: "default", isDefault: true, psOutput: ps)
        #expect(!pids.contains(54314))
        #expect(!pids.contains(70003))
        #expect(!pids.contains(70004))
    }

    @Test func subcommandsAndRemoteClientsAreNotLocalClients() {
        let pids = HerdrClientProcess.clientPids(session: "default", isDefault: true, psOutput: ps)
        #expect(!pids.contains(70005))
        #expect(!pids.contains(70007))
        #expect(!pids.contains(70008))
    }

    @Test func otherOptionsAfterTheSessionAreAllowed() {
        #expect(HerdrClientProcess.clientPids(session: "work", isDefault: false, psOutput: ps) == [70009])
    }

    @Test func ownerBundleIdsWalkDotPrefixes() {
        #expect(HerdrClientProcess.ownerBundleIds(of: "com.superlogical.rex.server")
            == ["com.superlogical.rex.server", "com.superlogical.rex"])
        #expect(HerdrClientProcess.ownerBundleIds(of: "com.googlecode.iterm2") == ["com.googlecode.iterm2"])
        #expect(HerdrClientProcess.ownerBundleIds(of: "single") == ["single"])
    }
}
