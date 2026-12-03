import XCTest
@testable import HauDiCore

final class DictionarySuggestionsTests: XCTestCase {
    private func entry(_ raw: String, _ final: String, date: Date = Date(timeIntervalSince1970: 1_795_000_000),
                       corrected: Bool = true, words: [TranscribedWord]? = nil) -> HistoryEntry {
        HistoryEntry(date: date, appName: nil, rawText: raw, finalText: final, engine: "whisper",
                     correctedBy: corrected ? "claude-opus-5-5" : nil, audioDuration: 2, transcriptionTime: 0.3,
                     correctionTime: corrected ? 1 : nil, note: nil, words: words)
    }

    private func terms(_ entries: [HistoryEntry], ignoring: Set<String> = []) -> [String] {
        DictionarySuggestions.compute(from: entries, ignoring: ignoring).map(\.term)
    }

    func testClaudeCorrectionBecomesSuggestion() {
        let list = DictionarySuggestions.compute(from: [
            entry("am urcat pe versel site-ul", "Am urcat pe Vercel site-ul."),
            entry("contul de Versăl e gata", "Contul de Vercel e gata."),
        ])
        XCTAssertEqual(list.map(\.term), ["Vercel"])
        XCTAssertEqual(list[0].count, 2)
        XCTAssertEqual(Set(list[0].heard.map(\.text)), ["versel", "Versăl"])
        XCTAssertNil(list[0].averageProbability)
    }

    func testRomanianSuffixIsStripped() {
        XCTAssertEqual(terms([entry("iamelul e gata", "YAML-ul e gata.")]), ["YAML"])
        // Same letters, only capitals and the hyphen differ: Claude fixes that anyway, there is nothing to learn.
        XCTAssertEqual(terms([entry("yamlul e gata", "YAML-ul e gata.")]), [])
        XCTAssertEqual(terms([entry("cu tochen-ul ăla", "cu token-ul ăla")]), ["token"])
        XCTAssertEqual(DictionarySuggestions.baseTerm("commit-urile").term, "commit")
        XCTAssertEqual(DictionarySuggestions.baseTerm("hau-di").term, "hau-di")
    }

    func testGrammarFixesAreNotSuggested() {
        XCTAssertEqual(terms([entry("cred că noi ținem minte să mergem așa", "Cred că noi ți-am spus să mergi așa.")]), [])
        XCTAssertEqual(terms([entry("la setarii am pus", "La Setări am pus")]), [])
        // Only capitals, diacritics or punctuation differ: nothing to learn.
        XCTAssertEqual(terms([entry("deci github e ok", "Deci GitHub e OK.")]), [])
    }

    func testPlainWordsNeedToRepeat() {
        let once = entry("pornesc cerverul acum", "Pornesc serverul acum.")
        XCTAssertEqual(terms([once]), [])
        XCTAssertEqual(terms([once, entry("si zerverul e bun", "Și serverul e bun.")]), ["serverul"])
    }

    func testMultiWordCorrectionKeepsOnlyTerms() {
        XCTAssertEqual(terms([entry("am editat.gitignor ieri", "am editat .gitignore ieri")]), [".gitignore"])
        XCTAssertEqual(Set(terms([entry("bazele post gres cu maisicuel merg", "bazele Postgres, MySQL merg")])),
                       ["Postgres", "MySQL"])
        XCTAssertEqual(terms([entry("de la CAPI vine", "de la ce API vine")]), ["API"])
    }

    func testSameWordCountPairsWordByWord() {
        let list = terms([entry("rulez cubectl-ul, elm-ul pe server", "rulez kubectl-ul, helm-ul pe server")])
        XCTAssertEqual(Set(list), ["kubectl", "helm"])
    }

    func testIgnoredUncorrectedAndNewestForm() {
        let old = Date(timeIntervalSince1970: 1_794_000_000)
        let new = Date(timeIntervalSince1970: 1_795_000_000)
        let entries = [
            entry("merge uaifai", "merge WiFi", date: old),
            entry("merge uaifai", "merge WiFi", date: old),
            entry("merge uai fai", "merge Wi-Fi", date: new),
            entry("la uaifai", "la uaifai", corrected: false),
        ]
        XCTAssertEqual(terms(entries), ["Wi-Fi"], "the newest form, not the most frequent one")
        XCTAssertEqual(terms(entries, ignoring: ["wifi"]), [])
    }

    func testAverageProbabilityFromWords() {
        let words = [TranscribedWord(text: " am", probability: 0.98), TranscribedWord(text: " zis", probability: 0.9),
                     TranscribedWord(text: " Licăns", probability: 0.61)]
        let list = DictionarySuggestions.compute(from: [entry("am zis Licăns", "Am zis LICENSE.", words: words)])
        XCTAssertEqual(list.map(\.term), ["LICENSE"])
        XCTAssertEqual(list[0].averageProbability ?? 0, 0.61, accuracy: 0.0001)
    }

    func testReplacementBlocks() {
        let blocks = DictionarySuggestions.replacements(heard: ["a", "b", "x", "d", "y", "z"], written: ["a", "b", "c", "d"])
        XCTAssertEqual(blocks.map { [$0.heard.lowerBound, $0.heard.upperBound, $0.written.lowerBound, $0.written.upperBound] },
                       [[2, 3, 2, 3]], "only the replacements with both sides non-empty")
        XCTAssertEqual(DictionarySuggestions.key("JSON-ul,"), "jsonul")
        XCTAssertEqual(DictionarySuggestions.key("Ștefănescu"), "stefanescu")
    }
}
