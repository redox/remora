import Foundation
import GRDB
import Testing
@testable import Storage

@Test func olderRecordingsKeepTheirTranscriptWithUnknownTranscriptionEngine() throws {
    let queue = try DatabaseQueue()
    let migrator = Migrations.make()
    try migrator.migrate(queue, upTo: "v9")
    let id = UUID()
    try queue.write { db in
        try db.execute(sql: """
            INSERT INTO local_meetings(id, started_at, client, title, transcript, interrupted, source_app, source_bundle)
            VALUES (?, ?, 'Zoom', 'Planning', 'Example transcript', 1, 'Zoom', 'us.zoom.xos')
            """, arguments: [id, Date()])
    }
    try migrator.migrate(queue)
    try queue.read { db in
        let row = try #require(try Row.fetchOne(db, sql: """
            SELECT transcript, interrupted, transcription_engine, interruption_reason FROM local_meetings WHERE id = ?
            """, arguments: [id]))
        #expect(row["transcript"] as String == "Example transcript")
        #expect(row["interrupted"] as Bool)
        #expect(row["interruption_reason"] as String? == nil)
        #expect(row["transcription_engine"] as Data? == nil)
    }
}
