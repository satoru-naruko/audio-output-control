import Foundation

/// UI strings are Japanese when the user's primary language is Japanese,
/// English otherwise (the CLI always prints English, like the Windows build).
enum L10n {
    static let isJapanese: Bool = {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("ja") ?? false
    }()
}

func tr(_ japanese: String, _ english: String) -> String {
    L10n.isJapanese ? japanese : english
}

struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
