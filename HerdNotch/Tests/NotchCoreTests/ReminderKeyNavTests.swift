import Foundation
import Testing

@testable import NotchCore

@Suite struct ReminderKeyNavTests {
    private let ids = ["a", "b", "c"]

    private func state(_ id: String? = "a", picking: Bool = false, option: SnoozeOption = .h1) -> ReminderKeyNavState {
        ReminderKeyNavState(selectedID: id, picking: picking, option: option)
    }

    @Test func nilSelectionInitialisesToFirstOnAnyKey() {
        var nav = state(nil)
        #expect(nav.handle(.down, ids: ids) == .consumed)
        #expect(nav.selectedID == "a")
        var other = state("gone")
        #expect(other.handle(.up, ids: ids) == .consumed)
        #expect(other.selectedID == "a")
    }

    @Test func upDownMoveAndStopAtEnds() {
        var nav = state("a")
        #expect(nav.handle(.up, ids: ids) == .consumed)
        #expect(nav.selectedID == "a")
        _ = nav.handle(.down, ids: ids)
        _ = nav.handle(.down, ids: ids)
        #expect(nav.selectedID == "c")
        _ = nav.handle(.down, ids: ids)
        #expect(nav.selectedID == "c")
        _ = nav.handle(.up, ids: ids)
        #expect(nav.selectedID == "b")
    }

    @Test func leftRightIgnoredWhileNotPicking() {
        var nav = state("b")
        #expect(nav.handle(.left, ids: ids) == .consumed)
        #expect(nav.handle(.right, ids: ids) == .consumed)
        #expect(nav == state("b"))
    }

    @Test func enterOpensPickerOnDefaultHour() {
        var nav = state("b", option: .m15)
        #expect(nav.handle(.enter, ids: ids) == .consumed)
        #expect(nav.picking)
        #expect(nav.option == .h1)
    }

    @Test func leftRightMoveAcrossOptionsAndStopAtEnds() {
        var nav = state("a", picking: true, option: .h1)
        _ = nav.handle(.right, ids: ids)
        _ = nav.handle(.right, ids: ids)
        #expect(nav.option == .h3)
        #expect(nav.handle(.right, ids: ids) == .consumed)
        #expect(nav.option == .h3)
        _ = nav.handle(.left, ids: ids)
        #expect(nav.option == .h2)
        for _ in 0..<6 { _ = nav.handle(.left, ids: ids) }
        #expect(nav.option == .m15)
    }

    @Test func upDownDoNothingWhilePicking() {
        var nav = state("b", picking: true, option: .m30)
        #expect(nav.handle(.up, ids: ids) == .consumed)
        #expect(nav.handle(.down, ids: ids) == .consumed)
        #expect(nav == state("b", picking: true, option: .m30))
    }

    @Test func enterEnterSnoozesOneHour() {
        var nav = state("b")
        _ = nav.handle(.enter, ids: ids)
        #expect(nav.handle(.enter, ids: ids) == .snooze(id: "b", option: .h1))
        #expect(!nav.picking)
        #expect(nav.selectedID == "b")
    }

    @Test func escapeClosesPickerThenPassesThrough() {
        var nav = state("a", picking: true, option: .h3)
        #expect(nav.handle(.escape, ids: ids) == .consumed)
        #expect(!nav.picking)
        #expect(nav.handle(.escape, ids: ids) == .passThrough)
    }

    @Test func selectionFollowsIDAcrossReorder() {
        var nav = state("b", picking: true, option: .h2)
        nav.reconcile(ids: ["c", "b", "a"], previousIDs: ids)
        #expect(nav.selectedID == "b")
        #expect(nav.picking)
        #expect(nav.option == .h2)
    }

    @Test func removedSelectionClosesPickerAndTakesNeighbour() {
        var nav = state("b", picking: true)
        nav.reconcile(ids: ["a", "c"], previousIDs: ids)
        #expect(nav.selectedID == "c")
        #expect(!nav.picking)
    }

    @Test func removedLastSelectionMovesToNewLast() {
        var nav = state("c")
        nav.reconcile(ids: ["a", "b"], previousIDs: ids)
        #expect(nav.selectedID == "b")
    }

    @Test func reconcileNilSelectionPicksFirstAndEmptyClears() {
        var nav = state(nil)
        nav.reconcile(ids: ids, previousIDs: [])
        #expect(nav.selectedID == "a")
        nav.reconcile(ids: [], previousIDs: ids)
        #expect(nav.selectedID == nil)
        #expect(!nav.picking)
    }

    @Test func dueAddsMinutesAndTruncatesSeconds() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 10, minute: 20, second: 45))!
        let expected: [SnoozeOption: (Int, Int)] = [
            .m15: (10, 35), .m30: (10, 50), .h1: (11, 20), .h2: (12, 20), .h3: (13, 20),
        ]
        for option in SnoozeOption.allCases {
            let due = option.due(from: now, calendar: calendar)
            let parts = calendar.dateComponents([.hour, .minute, .second], from: due)
            #expect(parts.hour == expected[option]!.0)
            #expect(parts.minute == expected[option]!.1)
            #expect(parts.second == 0)
        }
    }

    @Test func labels() {
        #expect(SnoozeOption.allCases.map(\.label) == ["15m", "30m", "1h", "2h", "3h"])
    }
}

@Suite struct ReminderKeyMappingTests {
    private func map(_ code: UInt16, repeat isRepeat: Bool = false, mods: Bool = false) -> ReminderKeyMapping {
        ReminderNavKey.from(keyCode: code, isRepeat: isRepeat, hasCommandOptionControl: mods)
    }

    @Test func mapsKeyCodes() {
        #expect(map(126) == .key(.up))
        #expect(map(125) == .key(.down))
        #expect(map(123) == .key(.left))
        #expect(map(124) == .key(.right))
        #expect(map(36) == .key(.enter))
        #expect(map(76) == .key(.enter))
        #expect(map(53) == .key(.escape))
    }

    @Test func repeatedReturnEnterEscAreConsumed() {
        for code: UInt16 in [36, 76, 53] { #expect(map(code, repeat: true) == .consumeRepeat) }
        #expect(map(125, repeat: true) == .key(.down))
    }

    @Test func commandOptionControlPassThrough() {
        for code: UInt16 in [126, 125, 123, 124, 36, 76, 53] {
            #expect(map(code, mods: true) == .passThrough)
            #expect(map(code, repeat: true, mods: true) == .passThrough)
        }
    }

    @Test func unmappedKeyPassesThrough() {
        #expect(map(0) == .passThrough)
    }

    @Test func enterOnStaleSelectionDoesNotOpenPicker() {
        var nav = ReminderKeyNavState(selectedID: "gone")
        #expect(nav.handle(.enter, ids: ["a", "b"]) == .consumed)
        #expect(!nav.picking)
        #expect(nav.selectedID == "a")
    }
}
