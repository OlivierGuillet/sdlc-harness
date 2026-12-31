import Foundation
import Testing

@testable import AppModule

struct LocalizationTests {
    @Test("REQ-ios-template-2.2 shows its texts in French or in English")
    func translatesEveryText() throws {
        // iOS shows this language when it has none of those that the user prefers.
        #expect(Bundle.main.developmentLocalization == "en")
        let keys = try catalogKeys()
        try #require(!keys.isEmpty)
        for key in keys {
            let english = text(key, in: "en")
            #expect(text(key, in: "de") == english, "\(key) in German")
            #expect(text(key, in: "fr") != english, "\(key) in French")
        }
    }

    private func text(_ key: String, in language: String) -> String {
        String(
            localized: LocalizedStringResource(
                String.LocalizationValue(key), locale: Locale(identifier: language), bundle: .main))
    }

    /// The keys of Localizable.xcstrings, as Xcode compiles it into the application.
    private func catalogKeys() throws -> [String] {
        let url = try #require(
            Bundle.main.url(
                forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "en"))
        let texts = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try #require(texts as? [String: Any]).keys.sorted()
    }
}
