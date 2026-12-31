import Dictation
import Foundation
import Testing

/// Ties the website's text to the code, as `FeatureGuideFiguresTests` does for the in-app guide.
@Suite struct SiteGuardTests {
    private static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    private static let pages = repository.appendingPathComponent("docs/site/pages")

    /// Usage-limit backoff is the only throttle on background work.
    @Test func sitePagesDoNotMentionABackgroundBudget() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.pages, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "html" }
        #expect(!files.isEmpty)
        for file in files {
            let page = try String(contentsOf: file, encoding: .utf8)
            let claimsBudget = page.contains(/(?i)(background|token)[^.]*budget|budget[^.]*(background|token)/)
            #expect(!claimsBudget, "\(file.lastPathComponent) mentions a background budget")
        }
    }

    /// Every popover mock-up shows an editable field, which offers every mode, and its Return arrow
    /// carries the selected mode's action name as its tooltip, as `EditBarView` does.
    @Test func homepagePopoversShowTheWritingModesInOrder() throws {
        let home = try String(contentsOf: Self.pages.appendingPathComponent("home.html"), encoding: .utf8)
        let popovers = home.matches(of: /(?s)<section class="demo-remora demo-editor"[^>]*>(.*?)<\/section>/)
            .map { String($0.output.1) }
        #expect(popovers.count == 5)
        for popover in popovers {
            let modes = try #require(popover.firstMatch(of: /(?s)<div class="demo-modes">(.*?)<\/div>/)).output.1
            let labels = modes.matches(of: /<span[^>]*>([^<]*)<\/span>/).map { String($0.output.1) }
            #expect(labels == EditVoiceRoute.Mode.allCases.map(\.rawValue))

            let selected = try #require(modes.firstMatch(of: /<span class="demo-selected">([^<]*)<\/span>/)).output.1
            let mode = try #require(EditVoiceRoute.Mode(rawValue: String(selected)))
            let title = mode.actionTitle(replacesSelection: mode == .edit)
            #expect(popover.contains("title=\"\(title) (Return)\""))
            #expect(!popover.contains(">\(title)<"), "\(title) is a tooltip, not a visible label")
        }
    }

    /// The homepage cards, the guide's table and the README's table each explain every mode, in the
    /// popover's order.
    @Test func modeComparisonsCoverEveryModeInOrder() throws {
        let expected = EditVoiceRoute.Mode.allCases.map(\.rawValue)
        let home = try String(contentsOf: Self.pages.appendingPathComponent("home.html"), encoding: .utf8)
        let guide = try String(contentsOf: Self.pages.appendingPathComponent("rewrite.html"), encoding: .utf8)
        let readme = try String(contentsOf: Self.repository.appendingPathComponent("README.md"), encoding: .utf8)

        #expect(home.matches(of: /<h4>([^<]*)<\/h4>/).map { String($0.output.1) } == expected)
        #expect(guide.matches(of: /<th scope="row">([^<]*)<\/th>/).map { String($0.output.1) } == expected)
        #expect(readme.matches(of: /(?m)^  \| \*\*(\w+)\*\* \|/).map { String($0.output.1) } == expected)
    }

    @Test func siteNamesTheModeThatOpensFirst() throws {
        let selection = EditVoiceRoute.Mode.preferred(replacesSelection: true).rawValue
        let caret = EditVoiceRoute.Mode.preferred(replacesSelection: false).rawValue
        let home = try String(contentsOf: Self.pages.appendingPathComponent("home.html"), encoding: .utf8)
        let guide = try String(contentsOf: Self.pages.appendingPathComponent("rewrite.html"), encoding: .utf8)

        #expect(home.contains("opens in \(selection) if you selected text, or in \(caret) if you didn’t"))
        #expect(guide.contains("Tap with text selected:</strong> the popover opens in <strong>\(selection)</strong>"))
        #expect(guide.contains("Tap with just a cursor:</strong> it opens in <strong>\(caret)</strong>"))
    }
}
