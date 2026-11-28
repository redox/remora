import Capture
import Foundation
import GRDB
import LLM
import Redaction
import Retrieval
import Storage

/// Prepared once after recording. Each spelling retains its evidence IDs so a later request
/// can drop forgotten or newly excluded sources without keeping a second vocabulary on disk.
public struct MeetingVocabulary: Sendable {
    public struct Term: Sendable {
        let name: String
        let daysBySnapshot: [Int64: Date]
        var relatedToTitle = false
    }

    private struct Page: Decodable, FetchableRecord {
        let title: String
        let aliases: [String]
        let ids: [Int64]
    }

    private let terms: [Term]
    private let hashes: [Int64: String]
    private let titleEvidence: Set<Int64>

    public struct Access: Equatable, Sendable {
        let exclusions: [String]
        let forgetAt: Date?
        let enabled: Bool

        public init(_ db: AppDatabase) throws {
            self = try db.reader.read { d in
                let forgetAt = try SettingsStore(db).value(Date.self, forKey: ForgetMarks.chatForgetAtKey, in: d)
                return try Self(exclusions: ExclusionStore.all(in: d), forgetAt: forgetAt, enabled: MeetingVocabulary.enabled(db, in: d))
            }
        }

        private init(exclusions: [String], forgetAt: Date?, enabled: Bool) {
            self.exclusions = exclusions
            self.forgetAt = forgetAt
            self.enabled = enabled
        }
    }

    @concurrent public static func prepare(_ db: AppDatabase, for hints: MeetingSpellingHints) async throws -> Self {
        try load(db, for: hints)
    }

    static func load(_ db: AppDatabase, for hints: MeetingSpellingHints? = nil) throws -> Self {
        let policy = SnapshotPolicy.current(db)
        let redactor = Redactor()
        let titleKeys = (hints?.titleWords ?? []).map { " " + TextFold.key($0) + " " }
        return try db.reader.read { d in
            guard !policy.deniesEverything, try enabled(db, in: d) else { return Self(terms: [], hashes: [:], titleEvidence: []) }
            let pages = try Page.fetchAll(d, sql: """
                SELECT title, aliases, snapshot_ids AS ids FROM wiki_pages
                WHERE type IN ('project', 'org', 'tool', 'topic')
                ORDER BY last_seen DESC, slug LIMIT 600
                """)
            var namesByID: [Int64: Set<String>] = [:]
            for page in pages {
                let names = ([page.title] + page.aliases.prefix(4)).filter {
                    TranscriptionKeyword.accepts($0) && redactor.redact($0) == $0
                }
                for id in page.ids.sorted(by: >).prefix(32) {
                    namesByID[id, default: []].formUnion(names)
                }
            }
            let allowed = Array(try DerivedPolicy.allowedIDs(Array(namesByID.keys), policy: policy, in: d))
            var evidence: [String: [Int64: Date]] = [:]
            var hashes: [Int64: String] = [:]
            var titleEvidence = Set<Int64>()
            for start in stride(from: 0, to: allowed.count, by: 250) {
                try Task.checkCancellation()
                let ids = allowed[start..<min(start + 250, allowed.count)]
                let snapshots = try Snapshot.filter(keys: Array(ids)).fetchCursor(d)
                while let snapshot = try snapshots.next(), let id = snapshot.id {
                    let written = " " + TextFold.key(snapshot.text) + " "
                    if titleKeys.contains(where: written.contains) { titleEvidence.insert(id) }
                    for name in namesByID[id] ?? [] where written.contains(" " + TextFold.key(name) + " ") {
                        let day = Calendar.current.startOfDay(for: snapshot.firstCapturedAt ?? snapshot.capturedAt)
                        evidence[name, default: [:]][id] = day
                        hashes[id] = snapshot.contentHash
                    }
                }
            }
            let terms = evidence.map { Term(name: $0.key, daysBySnapshot: $0.value) }.sorted { $0.name < $1.name }
            return Self(terms: terms, hashes: hashes, titleEvidence: titleEvidence)
        }
    }

    @concurrent public func keywords(for hints: MeetingSpellingHints, during passage: ClosedRange<TimeInterval>,
                                     in db: AppDatabase) async throws -> [String] {
        hints.keywords(during: passage, learned: try eligible(in: db))
    }

    func eligible(in db: AppDatabase) throws -> [Term] {
        guard !terms.isEmpty else { return [] }
        let policy = SnapshotPolicy.current(db)
        return try db.reader.read { d in
            guard try Self.enabled(db, in: d) else { return [] }
            let ids = Array(try DerivedPolicy.allowedIDs(Array(hashes.keys), policy: policy, in: d))
            var allowed = Set<Int64>()
            // Rolling capture can replace a snapshot's text in place under the same ID.
            for start in stride(from: 0, to: ids.count, by: 250) {
                let batch = Array(ids[start..<min(start + 250, ids.count)])
                let rows = try Row.fetchAll(d, Snapshot.filter(keys: batch).select(Column("id"), Column("content_hash")))
                for row in rows {
                    let id: Int64 = row["id"]
                    if hashes[id] == row["content_hash"] as String { allowed.insert(id) }
                }
            }
            return terms.compactMap { term in
                let live = term.daysBySnapshot.filter { allowed.contains($0.key) }
                return live.isEmpty ? nil : Term(name: term.name, daysBySnapshot: live, relatedToTitle: !titleEvidence.isDisjoint(with: live.keys))
            }
        }
    }

    private static func enabled(_ db: AppDatabase, in d: Database) throws -> Bool {
        try SettingsStore(db).value(Bool.self, forKey: MemorySettings.enabledKey, in: d) ?? true
    }
}
