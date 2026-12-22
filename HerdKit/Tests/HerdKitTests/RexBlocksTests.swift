import Testing
@testable import HerdKit

@Suite struct RexBlocksTests {
    @Test func blocksCarryTheirTabAndFocus() {
        let json = """
        {"session_id":"session:s","windows":[
          {"window_id":"window:1","focused_block_id":"block:b","layers":[
            {"kind":"tiled","blocks":[{"block_id":"block:a"},{"block_id":"block:b"}]},
            {"kind":"floating","blocks":[{"block_id":"block:c"},{"label":"no id"}]}]},
          {"window_id":"window:2","focused_block_id":"block:d","layers":[{"blocks":[{"block_id":"block:d"}]}]}]}
        """
        #expect(RexBlocks.blocks(windowListJSON: json) == [
            .init(session: "session:s", window: "window:1", block: "block:a", isFocusedInWindow: false),
            .init(session: "session:s", window: "window:1", block: "block:b", isFocusedInWindow: true),
            .init(session: "session:s", window: "window:1", block: "block:c", isFocusedInWindow: false),
            .init(session: "session:s", window: "window:2", block: "block:d", isFocusedInWindow: true),
        ])
    }

    @Test func unparseableWindowListIsEmpty() {
        #expect(RexBlocks.blocks(windowListJSON: "Error: no server").isEmpty)
        #expect(RexBlocks.blocks(windowListJSON: #"{"windows":[]}"#).isEmpty)
    }

    @Test func matchesForegroundOrChildPid() {
        let json = #"{"last_exit":null,"child":{"pid":1062,"name":"login"},"foreground":{"pid":54313,"name":"herdr"},"ancestors":[{"pid":1068}]}"#
        #expect(RexBlocks.shows(pid: 54313, processJSON: json))
        #expect(RexBlocks.shows(pid: 1062, processJSON: json))
        #expect(RexBlocks.shows(pid: 1068, processJSON: json))
        #expect(!RexBlocks.shows(pid: 7, processJSON: json))
        #expect(!RexBlocks.shows(pid: 54313, processJSON: "not json"))
    }

    @Test func ancestorOfTheForegroundCounts() {
        let json = #"{"child":{"pid":10},"foreground":{"pid":30},"ancestors":[{"pid":20},{"pid":10}]}"#
        #expect(RexBlocks.shows(pid: 20, processJSON: json))
        #expect(!RexBlocks.shows(pid: 99, processJSON: json))
    }

    @Test func blockLookupByIdInTheWindowList() {
        let json = #"{"session_id":"session:s","windows":[{"window_id":"window:1","focused_block_id":"block:b","layers":[{"blocks":[{"block_id":"block:a"},{"block_id":"block:b"}]}]}]}"#
        #expect(RexBlocks.block("block:b", windowListJSON: json)?.window == "window:1")
        #expect(RexBlocks.block("block:zz", windowListJSON: json) == nil)
    }

    @Test func appClientIsTheOneWithAppKind() {
        let json = #"{"clients":[{"client_id":"client:cli","principal":{"pid":5340}},{"client_id":"client:gui","info":{"kind":"app","platform":"macos"}}]}"#
        #expect(RexBlocks.appClientId(clientsJSON: json) == "client:gui")
        #expect(RexBlocks.appClientId(clientsJSON: #"{"clients":[]}"#) == nil)
    }
}
