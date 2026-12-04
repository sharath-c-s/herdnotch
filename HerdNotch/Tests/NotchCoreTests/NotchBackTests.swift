import Foundation
import Testing

@testable import NotchCore

@Suite struct NotchBackTests {
    private func next(
        search: Bool = false, reminders: Bool = false, quickAdd: Bool = false, pane: Bool = false,
        health: Bool = false
    ) -> NotchBackStep {
        NotchBack.next(
            searchMode: search, reminderOpen: reminders, quickAddOpen: quickAdd, paneExpanded: pane,
            onHealthPage: health)
    }

    @Test func eachLevelAlone() {
        #expect(next(search: true) == .exitSearch)
        #expect(next(reminders: true) == .reminders)
        #expect(next(quickAdd: true) == .cancelQuickAdd)
        #expect(next(pane: true) == .closePane)
        #expect(next(health: true) == .toSystemPage)
        #expect(next() == .collapse)
    }

    @Test func remindersBeatAnExpandedCard() {
        #expect(next(reminders: true, pane: true) == .reminders)
    }

    @Test func remindersBeatAQuickAddLeftOpenUnderneath() {
        #expect(next(reminders: true, quickAdd: true) == .reminders)
    }

    @Test func remindersOpenedFromHealthComeFirst() {
        #expect(next(reminders: true, health: true) == .reminders)
    }

    @Test func searchComesFirst() {
        #expect(next(search: true, reminders: true, quickAdd: true, pane: true, health: true) == .exitSearch)
    }

    @Test func quickAddBeforePaneAndPage() {
        #expect(next(quickAdd: true, pane: true, health: true) == .cancelQuickAdd)
        #expect(next(pane: true, health: true) == .closePane)
    }
}
