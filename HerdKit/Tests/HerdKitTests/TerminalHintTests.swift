import Testing
@testable import HerdKit

@Suite struct TerminalHintTests {
    private let orcaEnv = [
        "__CFBundleIdentifier": "com.stablyai.orca",
        "ORCA_TERMINAL_HANDLE": "term_0b29a532-c302-4cdf-b5b2-3e586335600b",
        "TERM_PROGRAM": "Orca",
    ]

    @Test func orcaHandleCountsOnlyForOrca() {
        #expect(TerminalHint.tab(environment: orcaEnv, appBundleId: "com.stablyai.orca")
            == .orca(handle: "term_0b29a532-c302-4cdf-b5b2-3e586335600b"))
        #expect(TerminalHint.tab(environment: orcaEnv, appBundleId: "com.googlecode.iterm2") == nil)
    }

    @Test func rexBlockCountsOnlyForRex() {
        let env = ["REX_BLOCK": "block:01a28a19-5c93-78f1-ba74-a59770f5fb39"]
        #expect(TerminalHint.tab(environment: env, appBundleId: "com.superlogical.rex")
            == .rex(block: "block:01a28a19-5c93-78f1-ba74-a59770f5fb39"))
        #expect(TerminalHint.tab(environment: env, appBundleId: "com.stablyai.orca") == nil)
    }

    @Test func malformedIdsAreRefused() {
        for bad in ["term_", "term_--help", "term_a b", "term_" + String(repeating: "a", count: 81), "xterm_abc", "term_é"] {
            let env = ["ORCA_TERMINAL_HANDLE": bad]
            if bad == "term_--help" {
                // Dashes are legal in ids; the value is one argv element and cannot become a flag.
                #expect(TerminalHint.tab(environment: env, appBundleId: TerminalHint.orcaBundleId) != nil)
            } else {
                #expect(TerminalHint.tab(environment: env, appBundleId: TerminalHint.orcaBundleId) == nil, "\(bad)")
            }
        }
        #expect(TerminalHint.tab(environment: ["REX_BLOCK": "block:a;rm"], appBundleId: "com.superlogical.rex") == nil)
    }

    @Test func bundleIdHintNeedsAPlausibleId() {
        #expect(TerminalHint.bundleId(environment: orcaEnv) == "com.stablyai.orca")
        #expect(TerminalHint.bundleId(environment: [:]) == nil)
        #expect(TerminalHint.bundleId(environment: ["__CFBundleIdentifier": "no dots here"]) == nil)
    }

    @Test func orcaSwitchResult() {
        #expect(TerminalHint.orcaSwitchSucceeded(json: #"{"id":"x","ok":true,"result":{}}"#))
        #expect(!TerminalHint.orcaSwitchSucceeded(json: #"{"ok":false,"error":{"code":"terminal_handle_stale"}}"#))
        #expect(!TerminalHint.orcaSwitchSucceeded(json: "garbage"))
    }
}
