import Dictation
import Foundation
import Testing

/// Ties the website's text to the code, as `FeatureGuideFiguresTests` does for the in-app guide.
@Suite struct SiteGuardTests {
    private static let pages = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/site/pages")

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

    /// The Rewrite demo shows the popover for an editable field, which offers every mode.
    @Test func homepageDemoShowsTheWritingModesInOrder() throws {
        let home = try String(contentsOf: Self.pages.appendingPathComponent("home.html"), encoding: .utf8)
        let demo = try #require(home.range(of: "id=\"demo-rewrite\""))
        let toolbar = try #require(home[demo.upperBound...]
            .firstMatch(of: /(?s)<div class="demo-toolbar"[^>]*>(.*?)<\/div>/)).output.1
        let labels = toolbar.matches(of: /<span[^>]*>([^<]*)<\/span>/).map { String($0.output.1) }
        #expect(labels.filter { $0 != "×" } == EditVoiceRoute.Mode.allCases.map(\.rawValue))
    }
}
