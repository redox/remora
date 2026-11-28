import AVFoundation
import Foundation
import Speech
import Synchronization

/// This closure runs immediately before a verified WAV is sent. The owner rechecks permission,
/// provider and source policy there, and uses the user's project-key transcription client.
public typealias MeetingCloudTranscribe = @MainActor @Sendable (Data, ClosedRange<TimeInterval>) async throws -> String

struct MeetingCloudPiece: Sendable {
    let audio: AnalyzerInput
    let start: TimeInterval
    let end: TimeInterval
}

/// Device callbacks stage only the interval since the last successful call-window observation.
/// A mute or window event discards it, including late callbacks dated before re-verification.
final class MeetingCloudStaging: Sendable {
    private struct State: Sendable {
        var pending: [MeetingCloudPiece] = []
        var suspended = false
        // Admission starts at the most recent re-verification after a privacy boundary. A
        // routine check only advances the end of the verified interval, since callbacks can lag.
        var minimumStart: TimeInterval = 0
        var verifiedThrough: TimeInterval = 0
        var frames = 0
        var epoch: UInt64 = 0
    }

    private let state = Mutex(State())
    static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    func conversionEpoch(at start: TimeInterval) -> UInt64? {
        state.withLock { state in
            !state.suspended && start >= state.minimumStart ? state.epoch : nil
        }
    }

    func append(_ input: AnalyzerInput, at start: TimeInterval, capturedDuration: TimeInterval? = nil) -> Bool {
        let count = Int(input.buffer.frameLength)
        guard count > 0, start.isFinite, start >= 0, input.buffer.format == Self.format else { return false }
        return state.withLock { state in
            guard !state.suspended, start >= state.minimumStart else { return true }
            guard state.pending.count < 2048, state.frames + count <= 16 * 16_000 else { return false }
            let end = start + max(Double(count) / Self.format.sampleRate, capturedDuration ?? 0)
            state.pending.append(MeetingCloudPiece(audio: input, start: start, end: end))
            state.frames += count
            return true
        }
    }

    /// Return any late arrivals already covered by the last verification before closing this interval.
    @discardableResult func invalidate() -> [MeetingCloudPiece] {
        state.withLock { state in
            let verified = Array(state.pending.prefix { $0.end <= state.verifiedThrough })
            state.pending.removeAll()
            state.frames = 0
            state.suspended = true
            state.epoch &+= 1
            state.verifiedThrough = 0
            return verified
        }
    }

    func confirm(through cutoff: TimeInterval, observedAt now: TimeInterval) -> [MeetingCloudPiece] {
        state.withLock { state in
            guard cutoff.isFinite, now.isFinite, cutoff <= now else { return [] }
            if state.suspended {
                state.suspended = false
                state.minimumStart = now
                return []
            }
            guard cutoff >= state.minimumStart, cutoff >= state.verifiedThrough else { return [] }
            let confirmed = Array(state.pending.prefix { $0.end <= cutoff })
            state.pending.removeFirst(confirmed.count)
            state.frames -= confirmed.reduce(0) { $0 + Int($1.audio.buffer.frameLength) }
            state.verifiedThrough = cutoff
            return confirmed
        }
    }
}

/// Only a local compression worker runs during capture. The uploader is invoked by stop(),
/// after the track is sealed, and expands one passage at a time.
@MainActor final class MeetingCloudChannel {
    nonisolated let staging = MeetingCloudStaging()
    private enum Event: Sendable {
        case samples([MeetingCloudPiece])
        case boundary
    }
    private let sink: AsyncStream<Event>.Continuation
    private var hasOpenPassage = false
    private let worker: Task<[MeetingAudioArchive.Passage], any Error>
    private var sealed = false

    init() {
        let (stream, sink) = AsyncStream<Event>.makeStream(bufferingPolicy: .bufferingOldest(16))
        self.sink = sink
        worker = Task.detached(priority: .utility) {
            var archive = MeetingAudioArchive()
            for await event in stream {
                try Task.checkCancellation()
                switch event {
                case .samples(let pieces):
                    for piece in pieces {
                        try Task.checkCancellation()
                        try archive.append(piece)
                    }
                case .boundary:
                    try archive.endPassage()
                }
            }
            try Task.checkCancellation()
            try archive.endPassage()
            return archive.passages
        }
    }

    func confirm(through cutoff: TimeInterval, observedAt now: TimeInterval) -> Bool {
        enqueue(staging.confirm(through: cutoff, observedAt: now))
    }

    func invalidate(endPassage: Bool = false) -> Bool {
        guard enqueue(staging.invalidate()) else { return false }
        guard endPassage, hasOpenPassage else { return true }
        hasOpenPassage = false
        if case .enqueued = sink.yield(.boundary) { return true }
        return false
    }

    private func enqueue(_ pieces: [MeetingCloudPiece]) -> Bool {
        guard !pieces.isEmpty else { return true }
        if case .enqueued = sink.yield(.samples(pieces)) {
            hasOpenPassage = true
            return true
        }
        return false
    }

    func seal() -> Bool {
        guard !sealed else { return true }
        sealed = true
        let accepted = invalidate()
        sink.finish()
        return accepted
    }

    func cancel() {
        worker.cancel()
        staging.invalidate()
        sink.finish()
    }

    func passages() async throws -> [MeetingAudioArchive.Passage] { try await worker.value }

    @concurrent static func transcribe(_ passage: MeetingAudioArchive.Passage,
                                       using upload: MeetingCloudTranscribe) async throws -> TranscriberResult? {
        let wav = try passage.wav()
        try Task.checkCancellation()
        do {
            let text: String
            do {
                text = try await upload(wav, passage.start...passage.end)
            } catch OpenAITranscription.Failure.httpStatus(let status) where [502, 503, 504].contains(status) {
                // The upload closure rechecks this recording, its key and its permissions on each attempt.
                try await Task.sleep(for: .milliseconds(500))
                try Task.checkCancellation()
                text = try await upload(wav, passage.start...passage.end)
            }
            try Task.checkCancellation()
            return TranscriberResult(text: text, isFinal: true, startSeconds: passage.start, endSeconds: passage.end)
        } catch OpenAITranscription.Failure.emptyTranscript {
            return nil
        }
    }
}
