import Foundation

/// The meeting selector and multipart encoder share the same budget and literal-term format.
public enum TranscriptionKeyword {
    public static let limit = 200

    public static func accepts(_ term: String) -> Bool {
        guard (2...48).contains(term.count), term.first?.isLetter == true,
              term.last?.isLetter == true || term.last?.isNumber == true,
              term.filter(\.isLetter).count >= 2, term.filter(\.isNumber).count <= 4,
              !term.lowercased().hasPrefix("sk-"),
              term.wholeMatch(of: /[A-Za-z]{3}-[A-Za-z]{4}-[A-Za-z]{3}/) == nil else { return false }
        let words = term.split(separator: " ", omittingEmptySubsequences: false)
        return words.count <= 4 && words.allSatisfy { word in
            word.split(separator: "-", omittingEmptySubsequences: false).allSatisfy { part in
                !part.isEmpty && part.allSatisfy { $0.isLetter || $0.isNumber }
            } && !word.isEmpty
        }
    }
}
