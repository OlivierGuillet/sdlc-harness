import Foundation
import Testing

@testable import AppModule

struct LocalizationTests {
    @Test("REQ-ios-template-2.2 shows its texts in French or in English")
    func translatesEveryText() throws {
        // iOS shows this language when it has none of those that the user prefers.
        #expect(Bundle.main.developmentLocalization == "en")
        let english = try compiledTexts(in: "en")
        let french = try compiledTexts(in: "fr")
        try #require(!english.isEmpty)
        for (key, text) in english {
            #expect(shown(key, in: "de") == shown(key, in: "en"), "\(key) in German")
            // A text that has plural forms in English and nothing in French is compiled into its key.
            let isMissing = french[key] == nil || (text is [String: Any] && french[key] as? String == key)
            #expect(!isMissing, "\(key) has no French translation")
        }
        // Use another text when the application no longer has this one.
        #expect(shown("homeGreeting", in: "fr") != shown("homeGreeting", in: "en"))
    }

    private func shown(_ key: String, in language: String) -> String {
        String(
            localized: LocalizedStringResource(
                String.LocalizationValue(key), locale: Locale(identifier: language), bundle: .main))
    }

    /// The texts of Localizable.xcstrings by key, as Xcode compiles them into the application. Those with plural forms
    /// are dictionaries, in a file that exists only when there are some.
    private func compiledTexts(in language: String) throws -> [String: Any] {
        var texts: [String: Any] = [:]
        for type in ["strings", "stringsdict"] {
            let url = Bundle.main.url(
                forResource: "Localizable", withExtension: type, subdirectory: nil, localization: language)
            guard let url else { continue }
            let content = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
            texts.merge(try #require(content as? [String: Any])) { _, variants in variants }
        }
        return texts
    }
}
