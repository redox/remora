import Foundation
import GRDB
import Storage

/// The user-facing library reads both indexes in a single snapshot. Only the reader loads a meeting's body.
public actor MeetingBrowser {
    public enum Scope: Hashable, Sendable { case all, recorded, imported }

    public struct Entry: Identifiable, Sendable {
        public enum ID: Hashable, Sendable {
            case recording(UUID)
            case imported(sourceID: UUID, remoteID: String)
        }

        public let id: ID
        public let title: String
        public let source: String
        public let startedAt: Date
    }

    public struct Cursor: Equatable, Sendable {
        fileprivate let date: Date
        fileprivate let rowID: Int64
        fileprivate let kind: Int
    }

    public struct Page: Sendable {
        public let entries: [Entry]
        public let next: Cursor?
    }

    private let db: AppDatabase
    public init(db: AppDatabase) { self.db = db }

    public func page(_ query: String, scope: Scope, after: Cursor? = nil, limit: Int = 50) throws -> Page {
        let match = FTSQuery.make(from: query)
        guard limit > 0, match != nil || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Page(entries: [], next: nil)
        }
        var parts: [String] = []
        if scope != .imported {
            parts.append(rows(table: "local_meetings", kind: 0, columns: """
                m.id AS identifier, NULL AS remote_id, m.client, m.source_app, m.source_bundle,
                m.source_title, m.source_url, m.source_path
                """, searching: match != nil, paging: after != nil))
        }
        if scope != .recorded {
            parts.append(rows(table: "imported_meetings", kind: 1, columns: """
                m.source_id AS identifier, m.remote_id, NULL AS client, NULL AS source_app, NULL AS source_bundle,
                NULL AS source_title, NULL AS source_url, NULL AS source_path
                """, searching: match != nil, paging: after != nil))
        }
        let sql = parts.joined(separator: " UNION ALL ") + " ORDER BY started_at DESC, sequence DESC, kind DESC"
        var args = StatementArguments()
        if let match { args += ["match": match] }
        if let after { args += ["date": after.date, "sequence": after.rowID, "kind": after.kind] }
        return try db.reader.read { d in
            let policy = try LocalMeetingLibrary.policy(in: d)
            let sources = try ImportedMeetingStore.sources(in: d)
            let cursor = try Row.fetchCursor(d, sql: sql, arguments: args)
            var entries: [Entry] = []
            var last: Cursor?
            while let row = try cursor.next() {
                try Task.checkCancellation()
                let kind: Int = row["kind"]
                let title: String = row["title"]
                let date: Date = row["started_at"]
                let id: Entry.ID
                let sourceName: String
                if kind == 0 {
                    guard LocalMeetingLibrary.allows(row, policy: policy) else { continue }
                    id = .recording(row["identifier"])
                    sourceName = row["client"]
                } else {
                    let sourceID: UUID = row["identifier"]
                    guard let source = sources.first(where: { $0.id == sourceID }),
                          MeetingImporter.allows(source, title: title, policy: policy) else { continue }
                    id = .imported(sourceID: sourceID, remoteID: row["remote_id"])
                    sourceName = source.provider.title
                }
                if entries.count == limit { return Page(entries: entries, next: last) }
                entries.append(Entry(id: id, title: title, source: sourceName, startedAt: date))
                last = Cursor(date: date, rowID: row["sequence"], kind: kind)
            }
            return Page(entries: entries, next: nil)
        }
    }

    public func importedDetail(sourceID: UUID, remoteID: String) throws -> ImportedMeeting? {
        try db.reader.read { d in
            guard let source = try ImportedMeetingStore.sources(in: d).first(where: { $0.id == sourceID }),
                  let meeting = try ImportedMeeting.fetchOne(d, key: ["source_id": sourceID, "remote_id": remoteID]),
                  try MeetingImporter.allows(source, title: meeting.title, policy: LocalMeetingLibrary.policy(in: d))
            else { return nil }
            return meeting
        }
    }

    private func rows(table: String, kind: Int, columns: String, searching: Bool, paging: Bool) -> String {
        var sql = "SELECT m.started_at, m.rowid AS sequence, \(kind) AS kind, m.title, \(columns) FROM \(table) m"
        var conditions: [String] = []
        if searching {
            sql += " JOIN \(table)_fts ON \(table)_fts.rowid = m.rowid"
            conditions.append("\(table)_fts MATCH :match")
        }
        if paging { conditions.append("(m.started_at, m.rowid, \(kind)) < (:date, :sequence, :kind)") }
        if !conditions.isEmpty { sql += " WHERE " + conditions.joined(separator: " AND ") }
        return sql
    }
}
