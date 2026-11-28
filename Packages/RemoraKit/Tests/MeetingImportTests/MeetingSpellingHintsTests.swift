import MeetingImport
import Testing

struct MeetingSpellingHintsTests {
    @Test func verifiedTitleAndNearbyCaptionsSupplyNamesForThisPassage() {
        var hints = MeetingSpellingHints(title: "Meet - Lunaro roadmap - Camera recording - Google Chrome - HiddenProfile")
        hints.observe(caption: "On utilise EchoStore avec Lunaro.", at: 42)
        hints.observe(caption: "Plus tard avec OrbitWorks.", at: 120)
        #expect(hints.keywords(during: 30...50) == ["Lunaro", "EchoStore"])
        #expect(hints.keywords(during: 115...125) == ["OrbitWorks", "Lunaro"])
    }

    @Test func ordinarySpeechBrowserChromeAndIdentifiersDoNotBecomeKeywords() {
        var hints = MeetingSpellingHints(title: "Meet - Weekly sync - Google Chrome - PrivateProfile")
        hints.observe(caption: "Bonjour tout le monde. Merci beaucoup !", at: 8)
        hints.observe(caption: "See Team@example.com https://HiddenProduct.example.com /tmp/SecretTeam AX-123 and abc-defg-hij.", at: 9)
        #expect(hints.keywords(during: 0...12).isEmpty)
    }

    @Test func hintsKeepTitleSpellingAndRecognizeMixedCaseBrands() {
        var hints = MeetingSpellingHints(title: "Lunaro")
        hints.observe(caption: "On utilise LUNARO sur macOS.", at: 6)
        #expect(hints.keywords(during: 5...7) == ["Lunaro", "macOS"])
    }

    @Test func shortListHasStableOrderWithoutRepeatedTerms() {
        var hints = MeetingSpellingHints(title: nil)
        hints.observe(caption: "Using AlphaOne BravoTwo CharlieCat DeltaDog EchoFox FoxtrotGo GolfHop HotelKit IndiaInk JulietJam KiloKey LimaLeaf AlphaOne.", at: 2)
        let terms = hints.keywords(during: 1...3)
        #expect(terms.count == 12)
        #expect(terms.first == "AlphaOne")
        #expect(Set(terms).count == terms.count)
        #expect(hints.keywords(during: 90...95).isEmpty)
    }
}
