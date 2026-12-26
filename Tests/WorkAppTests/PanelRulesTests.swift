import AppKit
import Foundation
import Testing
import WorkCore
@testable import WorkApp

@MainActor
@Suite struct PanelRulesTests {
    private func ids(_ names: String...) -> [AnyHashable] { names.map { AnyHashable($0) } }

    @Test func focusStaysOnTheSameRowWhenTheListChanges() {
        var keeper = FocusKeeper(ids: ids("a", "b", "c"))
        keeper.focused("b", among: ids("a", "b", "c"))
        #expect(keeper.changed(to: ids("b", "a", "c")) == AnyHashable("b"))
        keeper.focused(nil, among: ids("c", "b"))
        #expect(keeper.changed(to: ids("c", "b")) == AnyHashable("b"))
    }

    @Test func focusMovesToTheNextRowWhenItsOwnIsGone() {
        var keeper = FocusKeeper(ids: ids("a", "b", "c"))
        keeper.focused("b", among: ids("a", "b", "c"))
        #expect(keeper.changed(to: ids("a", "c")) == AnyHashable("c"))
        #expect(keeper.changed(to: ids("a")) == AnyHashable("a"))
        #expect(keeper.changed(to: []) == nil)
    }

    @Test func focusIsNotTakenBackFromAPersonWhoLeftTheList() {
        var keeper = FocusKeeper(ids: ids("a", "b"))
        keeper.focused("a", among: ids("a", "b"))
        keeper.focused(nil, among: ids("a", "b"))
        #expect(keeper.changed(to: ids("b", "a")) == nil)
        keeper.focused(ListKeys.whole, among: ids("b", "a"))
        #expect(keeper.changed(to: ids("a")) == nil)
    }

    @Test func thePanelOpensUnlessTheMacOpenedTheApp() {
        #expect(Opening.showsPanel(isFirst: true, isByLogin: false, opensAtLogin: true))
        #expect(Opening.showsPanel(isFirst: false, isByLogin: false, opensAtLogin: false))
        #expect(!Opening.showsPanel(isFirst: false, isByLogin: true, opensAtLogin: false))
        #expect(!Opening.showsPanel(isFirst: false, isByLogin: false, opensAtLogin: true))
    }

    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
    func quietTextIsReadable(_ name: NSAppearance.Name) throws {
        let isDark = name == .darkAqua || name == .accessibilityHighContrastDarkAqua
        let panel = isDark ? 0.16 : 0.965
        var ink = NSColor.quiet
        try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
            ink = NSColor.quiet.usingColorSpace(.sRGB) ?? ink
        }
        let highlight = isDark ? 1.0 : 0.0
        let hovered = [Double](repeating: panel * 0.93 + highlight * 0.07, count: 3)
        let tinted = zip([1.0, 0.58, 0.0], hovered).map { $0 * 0.1 + $1 * 0.9 }
        for background in [[Double](repeating: panel, count: 3), hovered, tinted] {
            let alpha = Double(ink.alphaComponent)
            let shown = background.map { Double(ink.redComponent) * alpha + $0 * (1 - alpha) }
            #expect(contrast(shown, background) >= 4.5)
        }
        let danger = NSColor.danger
        #expect(contrast([1, 1, 1], [danger.redComponent, danger.greenComponent, danger.blueComponent].map(Double.init)) >= 4.5)
    }

    private func contrast(_ left: [Double], _ right: [Double]) -> Double {
        func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        func light(_ color: [Double]) -> Double { linear(color[0]) * 0.2126 + linear(color[1]) * 0.7152 + linear(color[2]) * 0.0722 }
        let pair = [light(left), light(right)].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }
}
