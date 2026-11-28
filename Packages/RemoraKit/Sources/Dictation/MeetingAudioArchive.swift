import Foundation

/// One track of verified 16 kHz mono audio. A background consumer packs short PCM blocks
/// losslessly so a long meeting retains neither device buffers nor one large uncompressed WAV.
struct MeetingAudioArchive {
    struct Passage: Sendable {
        let start: TimeInterval
        let end: TimeInterval
        let blocks: [Data]

        func wav() throws -> Data {
            var pcm = Data()
            for block in blocks {
                try Task.checkCancellation()
                pcm.append(try (block as NSData).decompressed(using: .lzfse) as Data)
            }
            return DictationWAV.wrap(pcm)
        }
    }

    private(set) var passages: [Passage] = []
    private var blocks: [Data] = []
    private var pending = Data()
    private var start: TimeInterval?
    private var end: TimeInterval = 0
    private var frames = 0
    private var peak = 0
    private var quietFrames = 0

    mutating func append(_ piece: MeetingCloudPiece) throws {
        let buffer = piece.audio.buffer
        guard let pointer = buffer.int16ChannelData?[0] else { throw OpenAITranscription.Failure.invalidAudio }
        let count = Int(buffer.frameLength)
        let samples = UnsafeBufferPointer(start: pointer, count: count)
        if start != nil, piece.start - end > 0.25 { try endPassage() }
        var level = 0
        for sample in samples { level = max(level, abs(Int(sample))) }
        // Exactly silent leading buffers carry no speech. Keep even very quiet nonzero speech.
        if start == nil, level == 0 { return }
        if start == nil { start = piece.start }
        end = piece.end
        frames += count
        peak = max(peak, level)
        quietFrames = level <= min(256, peak / 12) ? quietFrames + count : 0
        pending.append(UnsafeRawBufferPointer(samples).bindMemory(to: UInt8.self))
        if pending.count >= 32_000 { try packBlock() }
        // Prefer a pause after a phrase. A longer pause also closes a short speaker turn.
        // Two minutes of uninterrupted speech still fit comfortably inside the WAV upload limit.
        if quietFrames >= 16_000 || (frames >= 6 * 16_000 && quietFrames >= 6_400) || frames >= 120 * 16_000 {
            try endPassage()
        }
    }

    mutating func endPassage() throws {
        guard let start else { return }
        try packBlock()
        passages.append(Passage(start: start, end: end, blocks: blocks))
        blocks = []
        self.start = nil
        frames = 0
        peak = 0
        quietFrames = 0
    }

    private mutating func packBlock() throws {
        guard !pending.isEmpty else { return }
        blocks.append(try (pending as NSData).compressed(using: .lzfse) as Data)
        pending.removeAll(keepingCapacity: true)
    }
}
