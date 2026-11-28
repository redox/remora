import Capture
import Foundation
import Storage
import Testing
@testable import MeetingImport

@Test func meetingBrowserPagesThroughBothSourcesAndRechecksExclusions() async throws {
    let db = try AppDatabase.inMemory()
    let store = ImportedMeetingStore(db)
    let source = MeetingSource(provider: .quill, endpoint: "http://127.0.0.1:8080/mcp")
    try store.save(source)
    let when = Date(timeIntervalSince1970: 1_700_000_000)
    for title in ["First", "Second", "Hidden"] {
        let meeting = ImportedMeeting(sourceID: source.id, remoteID: title, startedAt: when,
                                      title: title, body: "Agenda")
        _ = try store.write(meeting, source: source, generation: 0, now: when)
    }
    let recording = try await LocalMeetingLibrary(db: db).save(
        client: "Zoom", title: "Recording", startedAt: when, transcript: "Agenda", engine: .appleSpeech(language: "en-US"), interrupted: false,
        context: WindowContext(app: "Zoom", bundleID: "us.zoom.xos"), generation: 0)
    let browser = MeetingBrowser(db: db)
    try ExclusionStore(db).add("title:hidden")
    let first = try await browser.page("agen", scope: .all, limit: 2)
    let cursor = try #require(first.next)
    let second = try await browser.page("agen", scope: .all, after: cursor, limit: 2)
    #expect(Set((first.entries + second.entries).map(\.title)) == ["Recording", "First", "Second"])
    #expect(second.entries.count == 1 && second.next == nil)
    #expect(try await browser.page("", scope: .recorded).entries.map(\.id) == [.recording(recording)])
    #expect(try await browser.page("absent", scope: .all).entries.isEmpty)
    #expect(try await browser.page("???", scope: .all).entries.isEmpty)
    #expect(try await browser.importedDetail(sourceID: source.id, remoteID: "First")?.body == "Agenda")
    try ExclusionStore(db).add("app:quill")
    #expect(try await browser.page("", scope: .imported).entries.isEmpty)
    #expect(try await browser.importedDetail(sourceID: source.id, remoteID: "First") == nil)
}

@Test func olderMeetingsRemainReachableBeyondTheFirstHundredResults() async throws {
    let db = try AppDatabase.inMemory()
    let source = MeetingSource(provider: .compatible, endpoint: "http://127.0.0.1:8080/mcp")
    let store = ImportedMeetingStore(db)
    try store.save(source)
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    for index in 0..<110 {
        let meeting = ImportedMeeting(sourceID: source.id, remoteID: String(index),
                                      startedAt: start.addingTimeInterval(Double(index)),
                                      title: "Review \(index)", body: "Agenda")
        _ = try store.write(meeting, source: source, generation: 0, now: start)
    }
    let browser = MeetingBrowser(db: db)
    let first = try await browser.page("", scope: .all)
    let firstCursor = try #require(first.next)
    let second = try await browser.page("", scope: .all, after: firstCursor)
    let secondCursor = try #require(second.next)
    let third = try await browser.page("", scope: .all, after: secondCursor)
    #expect((first.entries + second.entries + third.entries).map(\.title) == (0..<110).reversed().map { "Review \($0)" })
    #expect(third.next == nil)
    let oldest = try #require(try await browser.importedDetail(sourceID: source.id, remoteID: "0"))
    try store.forget(oldest)
    #expect(try await browser.importedDetail(sourceID: source.id, remoteID: "0") == nil)
    try store.disconnect(source)
    #expect(try await browser.page("", scope: .all).entries.isEmpty)
}
