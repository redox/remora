import Capture
import Foundation
import GRDB
import Storage
import Testing
@testable import MeetingImport

struct MeetingVocabularyTests {
    @Test func writingOnSeparateDaysAndMeetingContextSelectSpokenVocabulary() throws {
        let db = try AppDatabase.inMemory()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func capture(_ text: String, daysAgo: Int, app: String = "Notes") throws -> Int64 {
            let stamp = now.addingTimeInterval(-86_400 * Double(daysAgo))
            let row = try SnapshotStore(db).insert(Snapshot(capturedAt: stamp, app: app, text: text,
                contentHash: UUID().uuidString, source: .ax))
            return try #require(row.id)
        }
        let one = try capture("Robin says Lunaro uses shadow lanes.", daysAgo: 0)
        let two = try capture("Lunaro is ready.", daysAgo: 1)
        let other = try capture("OrbitWorks", daysAgo: 0)
        let restricted = try capture("PrivateProject", daysAgo: 0, app: "Vault Example")
        for (name, ids) in [("Lunaro", [one, two]), ("shadow lanes", [one]), ("OrbitWorks", [other]),
                            ("Unsupported", [one, two]), ("PrivateProject", [restricted])] {
            try db.writer.write { d in
                _ = try WikiStore.insert(WikiPage(slug: Slug.make(name), type: .project, title: name,
                    firstSeen: now, lastSeen: now, snapshotIDs: ids, updatedAt: now), in: d)
            }
        }
        let memory = try MeetingVocabulary.load(db)
        func hints(_ title: String) throws -> [String] {
            try MeetingSpellingHints(title: title).keywords(during: 0...10, learned: memory.eligible(in: db))
        }
        let participant = MeetingSpellingHints(title: "Meet - Robin weekly")
        let scoped = try MeetingVocabulary.load(db, for: participant)
        #expect(try participant.keywords(during: 0...10, learned: scoped.eligible(in: db)).contains("shadow lanes"))
        #expect(try hints("Weekly sync") == ["Lunaro"])
        #expect(try hints("Lunaro") == ["Lunaro", "shadow lanes"])
        #expect(try memory.eligible(in: db).contains { $0.name == "PrivateProject" })
        try ExclusionStore(db).add("app:Vault Example")
        #expect(try !memory.eligible(in: db).contains { $0.name == "PrivateProject" })
        #expect(try !hints("Weekly sync").contains("PrivateProject"))
        try SnapshotStore(db).delete(ids: [two], now: now)
        #expect(try hints("Weekly sync").isEmpty)
        try db.writer.write { d in
            try d.execute(sql: "UPDATE snapshots SET text = ?, content_hash = ? WHERE id = ?",
                          arguments: ["Unrelated revised text", "new-content", one])
        }
        #expect(try !scoped.eligible(in: db).contains { $0.name == "shadow lanes" })
        try MemorySettings(SettingsStore(db)).setEnabled(false)
        #expect(try memory.eligible(in: db).isEmpty)
        #expect(try hints("Lunaro") == ["Lunaro"])
    }

    @Test func hintBudgetsExposeTheHomophoneTradeoffWithoutAssumingTheTranscript() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        func term(_ name: String, _ id: Int64, days: Int) -> MeetingVocabulary.Term {
            .init(name: name, daysBySnapshot: Dictionary(uniqueKeysWithValues: (0..<days).map {
                (id + Int64($0), date.addingTimeInterval(-86_400 * Double($0)))
            }))
        }
        // Forty more frequent terms and 180 less frequent terms control the baseline rank.
        let distractors = (0..<220).map { term("Project \($0)", Int64(100 + 10 * $0), days: $0 < 40 ? 4 : 2) }
        let brand = term("Sorare", 1, days: 3)
        let project = term("Meridian", 1, days: 1)
        let learned = distractors + [brand, project]
        let cases = [
            ("Meridian", "I used to work at so rare.", [false, true, true, true]),
            ("Weekly sync", "An event like this is so rare.", [false, false, true, true]),
            ("Weekly sync", "Dans ce rare cas on attend.", [false, false, true, true])
        ]
        for (title, caption, expected) in cases {
            var hints = MeetingSpellingHints(title: title)
            hints.observe(caption: caption, at: 2)
            for (index, limit) in [0, 10, 50, 200].enumerated() {
                let selected = hints.keywords(during: 0...5, learned: learned, limit: limit)
                #expect(selected.count == limit)
                #expect(selected.contains("Sorare") == expected[index])
            }
        }
        var neutral = MeetingSpellingHints(title: "Weekly sync")
        neutral.observe(caption: "It is so rare.", at: 2)
        #expect(!neutral.keywords(during: 0...5, learned: [term("Sorare", 1, days: 1)]).contains("Sorare"))
    }
}
