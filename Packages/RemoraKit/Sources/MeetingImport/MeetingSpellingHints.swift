import Foundation
import LLM
import Redaction
import Storage

/// Ephemeral spelling evidence from one verified call. Only literal words enter the API's keyword field.
public struct MeetingSpellingHints: Sendable {
    let titleWords: [String]
    private let titleContext: String
    private var observations: [(time: TimeInterval, words: [String], context: String)] = []
    private static let redactor = Redactor()
    private static let punctuation = CharacterSet(charactersIn: ".,:;!?()[]«»“”\"")
    private static let generic: Set<String> = [
        "audio", "appel", "atelier", "call", "camera", "chat", "chrome", "daily", "discussion", "équipe",
        "google", "hebdomadaire", "meet", "meeting", "microsoft", "planning", "point", "projet", "project",
        "quarterly", "recording", "réunion", "review", "roadmap", "standup", "sync", "team", "teams", "weekly", "zoom"
    ]

    public init(title: String?) {
        // The native browser title can append capture status, browser and profile after the topic.
        var topic = String((title ?? "").prefix(512)).replacingOccurrences(of: "\u{a0}", with: " ")
        for prefix in ["Meet - ", "Meet – ", "Zoom Meeting - ", "Microsoft Teams - "] where topic.hasPrefix(prefix) {
            topic.removeFirst(prefix.count)
        }
        for separator in [" - ", " – ", " — ", " | "] {
            if let suffix = topic.range(of: separator) { topic = String(topic[..<suffix.lowerBound]) }
        }
        titleContext = Self.context(topic)
        titleWords = Self.candidates(in: topic, title: true)
    }

    public mutating func observe(caption: String, at time: TimeInterval) {
        let words = Self.candidates(in: caption, title: false)
        observations.append((time, words, Self.context(caption)))
    }

    public func keywords(during passage: ClosedRange<TimeInterval>, learned: [MeetingVocabulary.Term] = [],
                         limit: Int = TranscriptionKeyword.limit) -> [String] {
        let nearby = observations.filter { passage.contains($0.time) }
        let captions = nearby.map(\.context).joined(separator: "|")
        var scores: [String: Int] = [:]
        var spelling: [String: String] = [:]
        var order: [String] = []
        func add(_ word: String, weight: Int) {
            let key = TextFold.fold(word)
            if scores[key] == nil { order.append(key); spelling[key] = word }
            scores[key, default: 0] = max(scores[key, default: 0], weight)
        }
        let anchors = Set(learned.filter { !Self.generic.contains(TextFold.key($0.name)) && titleContext.contains(" " + TextFold.key($0.name) + " ") }
            .flatMap { $0.daysBySnapshot.keys })
        // Joining adjacent caption words can recover a split name. Demand independent topic
        // evidence before boosting it, since ordinary speech can have exactly the same sounds.
        let joinedWords = Set(nearby.flatMap { observation in
            let words = observation.context.split(separator: " ")
            return zip(words, words.dropFirst()).map { String($0) + $1 }
        })
        for term in learned {
            let key = TextFold.key(term.name)
            guard !Self.generic.contains(key) else { continue }
            let days = Set(term.daysBySnapshot.values).count
            let related = term.relatedToTitle || !anchors.isDisjoint(with: term.daysBySnapshot.keys)
            let mentions = " " + key + " "
            let weight: Int
            if captions.contains(mentions) { weight = 600 }
            else if titleContext.contains(mentions) { weight = 500 }
            else if related && joinedWords.contains(key) { weight = 450 }
            else if related { weight = 200 }
            else if days >= 2 { weight = 0 }
            else { continue }
            add(term.name, weight: weight + min(days, 99))
        }
        for word in titleWords { add(word, weight: 300) }
        for observation in nearby {
            for word in observation.words {
                add(word, weight: titleWords.contains(word) ? 550 : 400)
            }
        }
        // Swift's stable sort preserves a deterministic order among equally ranked terms.
        return order.sorted { scores[$0, default: 0] > scores[$1, default: 0] }
            .prefix(max(0, min(limit, TranscriptionKeyword.limit))).compactMap { spelling[$0] }
    }

    private static func context(_ text: String) -> String {
        let words = redactor.redact(text).split(whereSeparator: \.isWhitespace).map {
            let token = String($0).trimmingCharacters(in: punctuation)
            return token.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } ? TextFold.key(token) : "|"
        }
        return " " + words.joined(separator: " ") + " "
    }

    private static func candidates(in text: String, title: Bool) -> [String] {
        var result: [String] = []
        var sentenceStart = true
        for raw in redactor.redact(text).split(whereSeparator: \.isWhitespace) {
            let word = String(raw).trimmingCharacters(in: punctuation)
            let startsSentence = sentenceStart
            sentenceStart = raw.last.map { ".!?".contains($0) } == true
            // Inspect whole tokens so a URL, email, key or room code cannot contribute fragments.
            let internalCapital = word.dropFirst().contains(where: \.isUppercase)
            guard (3...32).contains(word.count), word.allSatisfy(\.isLetter),
                  (word.first?.isUppercase == true || internalCapital), !generic.contains(word.lowercased()),
                  title || !startsSentence || internalCapital,
                  !result.contains(word) else { continue }
            result.append(word)
            if result.count == 32 { break }
        }
        return result
    }
}
