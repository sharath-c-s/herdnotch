import CoreGraphics
import Testing

@testable import NotchGeometry

@Suite struct SystemLayoutTests {

    @Test func collapsedShelfGrowsTheCardColumns() {
        let panel = CGSize(width: 760, height: 432)
        let open = SystemLayout(panel: panel)
        let closed = SystemLayout(panel: panel, shelfExpanded: false)

        #expect(closed.shelf.height == 32)
        #expect(closed.reminders.maxY - open.reminders.maxY == 44)
        #expect(closed.keepAwake == open.keepAwake)
    }
    static let panels = [
        CGSize(width: 720, height: 320), CGSize(width: 760, height: 432), CGSize(width: 1000, height: 560),
    ]

    @Test(arguments: panels)
    func cardsDoNotOverlapAndStayInsidePanel(panel: CGSize) {
        let layout = SystemLayout(panel: panel)
        let frames = [layout.nowPlaying, layout.reminders, layout.keepAwake, layout.shelf]
        let bounds = CGRect(origin: .zero, size: panel)

        for (index, frame) in frames.enumerated() {
            #expect(bounds.contains(frame))
            #expect(frame.minY >= layout.band.maxY)
            for other in frames[(index + 1)...] {
                #expect(!frame.intersects(other))
            }
        }
    }

    @Test(arguments: panels)
    func bandAndShelfMatchBentoSoNothingMovesOnPageSwitch(panel: CGSize) {
        let system = SystemLayout(panel: panel)
        let bento = BentoLayout(panel: panel)

        #expect(system.band == bento.band)
        #expect(system.bandLeftWidget == bento.bandLeftWidget)
        #expect(system.bandRightWidget == bento.bandRightWidget)
        #expect(system.shelf == bento.shelf)
    }

    @Test(arguments: panels)
    func topRowPairsNowPlayingWithKeepAwakeAndRemindersSpanTheWidth(panel: CGSize) {
        let system = SystemLayout(panel: panel)
        let rightX = panel.width - BentoLayout.margin - BentoLayout.rightColumnWidth

        #expect(system.nowPlaying.minX == BentoLayout.margin)
        #expect(system.nowPlaying.width == rightX - BentoLayout.gutter - BentoLayout.margin)
        #expect(system.nowPlaying.minY == BentoLayout.cardsTop)
        #expect(system.keepAwake.minX == rightX)
        #expect(system.keepAwake.width == BentoLayout.rightColumnWidth)
        #expect(system.keepAwake.minY == BentoLayout.cardsTop)
        #expect(system.keepAwake.height == system.nowPlaying.height)
        #expect(system.reminders.minX == BentoLayout.margin)
        #expect(system.reminders.maxX == panel.width - BentoLayout.margin)
        #expect(system.reminders.minY - system.nowPlaying.maxY == BentoLayout.gutter)
        #expect(system.shelf.minY - system.reminders.maxY == BentoLayout.gutter)
    }

    @Test func nowPlayingKeepsItsHeightWhenThereIsRoom() {
        let layout = SystemLayout(panel: CGSize(width: 760, height: 432))

        #expect(layout.nowPlaying == CGRect(x: 16, y: 54, width: 464, height: 128))
        #expect(layout.keepAwake == CGRect(x: 492, y: 54, width: 252, height: 128))
        #expect(layout.reminders == CGRect(x: 16, y: 194, width: 728, height: 134))
    }

    @Test func minimumSizeSplitsTheHeightEvenly() {
        let layout = SystemLayout(panel: CGSize(width: 720, height: 320))

        #expect(layout.nowPlaying == CGRect(x: 16, y: 54, width: 424, height: 75))
        #expect(layout.keepAwake == CGRect(x: 452, y: 54, width: 252, height: 75))
        #expect(layout.reminders == CGRect(x: 16, y: 141, width: 688, height: 75))
    }

    @Test(arguments: panels)
    func keepAwakeRowsFitWithoutScrollingAtEverySize(panel: CGSize) {
        let layout = SystemLayout(panel: panel)
        let metrics = KeepAwakeMetrics.fitting(cardHeight: layout.keepAwake.height)

        #expect(metrics.contentHeight <= layout.keepAwake.height)
    }

    @Test func minimumSizeCompactsTheKeepAwakeCardAndLargerKeepsTheHeader() {
        let small = SystemLayout(panel: CGSize(width: 720, height: 320))
        let large = SystemLayout(panel: CGSize(width: 1000, height: 560))

        #expect(KeepAwakeMetrics.fitting(cardHeight: small.keepAwake.height) == .compact)
        #expect(KeepAwakeMetrics.fitting(cardHeight: large.keepAwake.height) == .regular)
    }
}
