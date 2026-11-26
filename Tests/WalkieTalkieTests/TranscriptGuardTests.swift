import XCTest
@testable import WalkieTalkie

/// `TranscriptGuard` on sentences out of `voice-corpus/corpus.jsonl` (2026-11-04):
/// what Wispr delivered and what the local model heard on the same WAV.
final class TranscriptGuardTests: XCTestCase {

    private func held(_ text: String, unformatted: String? = nil, duration: TimeInterval = 5,
                      words: [TimedWord]? = nil) -> DictationResult {
        DictationResult(text: text, language: nil, audio: nil, duration: duration, engine: "wispr-flow",
                        warning: nil, delivery: .route, via: "wispr-history", markersInAudio: false,
                        engineLabel: "", words: words, unformatted: unformatted)
    }

    private func local(_ text: String) -> DictationResult {
        DictationResult(text: text, language: "pt", audio: nil, duration: 5, engine: "whisper-local",
                        warning: nil, delivery: .route, via: "local-forced", markersInAudio: true, engineLabel: "")
    }

    private func isWhole(_ text: String, line: UInt = #line) {
        guard case .wholeTake = TranscriptGuard.judge(text) else {
            return XCTFail("\(text) → \(String(describing: TranscriptGuard.judge(text)))", line: line)
        }
    }

    func testAnotherAlphabetIsSeen() {
        isWhole("مغربية.")
        isWhole("Чыфатчымат поккок")
        isWhole("시청해 주셔서 감사합니다")
        isWhole("Selected text 1. 去呀呀")
    }

    func testAnotherLanguageInLatinLettersIsSeen() {
        isWhole("Trebuie să arăt asta pe ecran și să demonstrez în șapte cazuri.")
        isWhole("to czekaj, najpierw jak ja kliknę raz. Po strzałce to kliknąłem sobie Enter?")
        isWhole("Dak diktée dakuma, ngou daay Enter?")
        isWhole("È scatta bocca castello come evidente. Selected text 1")
    }

    func testWhatHeReallySaysPasses() {
        for text in ["JDBC connection pool starvation",
                     "Stop asking me to test myself. Do test yourselves using Codex.",
                     "test, test, test, test",
                     "Faço um commit no branch de teste e dou push.",
                     "Que carro é que eu tenho?",
                     "Calcula a área com π e o raio dado.",
                     "Põe α e β na fórmula do quadro.",
                     "Estás a ver o ficheiro no ecrã?",
                     "Screenshot 1"] {
            XCTAssertNil(TranscriptGuard.judge(text), text)
        }
    }

    func testARunInsideGoodWordsIsLocated() {
        let text = "Onde estás, pá? ما هذا الميكروفون"
        guard case .foreignRun(let a, let b, _) = TranscriptGuard.judge(text + " " + String(repeating: "palavra boa ", count: 40)) else {
            return XCTFail("not a run")
        }
        XCTAssertEqual(a, 16)
        XCTAssertEqual(b, text.count)
    }

    func testTheLocalTailReplacesAForeignTail() {
        let head = String(repeating: "Tenho de mostrar isto no ecrã. ", count: 4)
        let s = held(head + "E demonstra em sete de sete casos Ε κοπυλόις πορνίτς.", duration: 30)
        let r = TranscriptGuard.resolve(s, retry: local(
            head + "E demonstra sete de sete casos com copilot ligado.Sci."))
        XCTAssertEqual(r.outcome, "spliced")
        XCTAssertTrue(r.sentence.text.hasSuffix("em sete de sete casos com copilot ligado. Sci."), r.sentence.text)
        XCTAssertEqual(r.sentence.via, "wispr-history")
    }

    func testAMidSentenceRunKeepsTheWordsAfterIt() {
        let tail = String(repeating: "Estuda um pouco como é que deve ficar no céu. ", count: 3)
        let r = TranscriptGuard.resolve(held("Já estudaste少し física dos relâmpagos, sim? " + tail, duration: 16),
                                        retry: local("Já estudaste a fisica dos relampagos, sim? " + tail))
        XCTAssertEqual(r.outcome, "spliced")
        XCTAssertTrue(r.sentence.text.hasPrefix("Já estudaste a física dos relâmpagos"), r.sentence.text)
    }

    func testAFewOrphanWordsAfterTheRunGoWithIt() {
        let head = String(repeating: "Na barra do lado do viewpoint vê-se a mudança. ", count: 4)
        let r = TranscriptGuard.resolve(held(head + "Pintaste-me todo o „Το territorio corriere loro”.", duration: 30),
                                        retry: local(head + "Pintaste-me todo o mapa dos estafetas."))
        XCTAssertEqual(r.outcome, "spliced")
        XCTAssertTrue(r.sentence.text.hasSuffix("todo o mapa dos estafetas."), r.sentence.text)
    }

    /// 2026-09-27, 33 s: the local model said `Thank you. Thank you.` and nothing else.
    func testAHallucinationNeverReplacesThirtySecondsOfSpeech() {
        let good = String(repeating: "Traduz o conteúdo para inglês e mantém o texto curto. ", count: 5)
        let r = TranscriptGuard.resolve(held(good + "Βασανιζόταν το ποιμεν", duration: 33.7),
                                        retry: local("Thank you. Thank you."))
        XCTAssertEqual(r.outcome, "cut")
        XCTAssertEqual(r.sentence.text, good.trimmingCharacters(in: .whitespaces))
    }

    func testAWholeForeignTakeTakesTheLocalWords() {
        let r = TranscriptGuard.resolve(held("Dak diktée dakuma, ngou daay Enter?", duration: 7),
                                        retry: local("Se ditares agora, não carregas no Enter?"))
        XCTAssertEqual(r.outcome, "replaced")
        XCTAssertEqual(r.sentence.text, "Se ditares agora, não carregas no Enter?")
        XCTAssertEqual(r.sentence.via, TranscriptGuard.via)
    }

    func testTheLocalModelsInventionsAreSeen() {
        XCTAssertNotNil(TranscriptGuard.judgeLocal("Thank you.", duration: 6))
        XCTAssertNotNil(TranscriptGuard.judgeLocal("Thank you. Thank you.", duration: 33))
        XCTAssertNotNil(TranscriptGuard.judgeLocal("Bine.", duration: 20))
        XCTAssertNotNil(TranscriptGuard.judgeLocal("Вот я требую ye vs vs", duration: 7))
        XCTAssertNil(TranscriptGuard.judgeLocal("Move this from here to here. Thank you.", duration: 5))
        XCTAssertNil(TranscriptGuard.judgeLocal("Bine.", duration: 2))
        XCTAssertNil(TranscriptGuard.judgeLocal("Screenshot 1.", duration: 8))
    }

    func testScribesAnswerIsMarkedAsItsOwn() {
        var scribe = local("Se ditares agora, não carregas no Enter?")
        scribe = DictationResult(text: scribe.text, language: "por", audio: nil, duration: 7, engine: "elevenlabs",
                                 warning: nil, delivery: .route, via: TranscriptGuard.scribeVia, markersInAudio: true, engineLabel: "")
        let r = TranscriptGuard.resolve(held("Dak diktée dakuma, ngou daay Enter?", duration: 7), retry: scribe)
        XCTAssertEqual(r.sentence.via, TranscriptGuard.scribeVia)
    }

    func testTheLocalModelsOwnWordsAreReplacedWholeOrKept() {
        var mine = held("Thank you.", duration: 6)
        mine = DictationResult(text: mine.text, language: "en", audio: nil, duration: 6, engine: "whisper-local",
                               warning: nil, delivery: .route, via: "local-whisper", markersInAudio: true, engineLabel: "")
        XCTAssertEqual(TranscriptGuard.resolve(mine, retry: nil).outcome, "kept")
        XCTAssertEqual(TranscriptGuard.resolve(mine, retry: nil).sentence.warning, TranscriptGuard.unfixed)
    }

    func testNoUsableRetryStillDeliversTheSentence() {
        for retry in [nil, local("Я покупал"), local("Thank you.")] {
            let r = TranscriptGuard.resolve(held("Я покупал в этом магазине только молочные продукты", duration: 7), retry: retry)
            XCTAssertEqual(r.outcome, "kept")
            XCTAssertTrue(r.sentence.text.hasPrefix("Я покупал"))
            XCTAssertEqual(r.sentence.warning, TranscriptGuard.unfixed)
        }
    }

    /// A prompt carries `unformatted`, a plain sentence `text`: each is mended.
    func testBothFieldsAreMended() {
        let head = String(repeating: "Quando o deixei correr e apanhou a imagem, ela volta. ", count: 4)
        let r = TranscriptGuard.resolve(held(head + "Pronto, funciona bem.", unformatted: head + "volta a animação Камикадзе.", duration: 30),
                                        retry: local(head + "volta a animação Kamikaze."))
        XCTAssertEqual(r.sentence.text, head + "Pronto, funciona bem.")
        XCTAssertTrue(r.sentence.unformatted?.hasSuffix("volta a animação Kamikaze.") == true, r.sentence.unformatted ?? "")
    }

    /// `ShotMarker.place` rebuilds a timed sentence from its words: no splice.
    func testTimedWordsAreNeverSpliced() {
        let good = String(repeating: "Tenho de mostrar isto no ecrã. ", count: 4)
        let timed = [TimedWord(text: "x", start: 0, end: 1, isSpacing: false)]
        let r = TranscriptGuard.resolve(held(good + "кончено", duration: 12, words: timed), retry: local(good + "pronto"))
        XCTAssertEqual(r.outcome, "replaced")
    }

    // MARK: - The sign-off Whisper invents (2026-11-12)

    func testASignOffAloneIsSilence() {
        XCTAssertTrue(TranscriptGuard.stockOnly("Thank you."))
        XCTAssertTrue(TranscriptGuard.stockOnly(" Thank you. Thank you."))
        XCTAssertTrue(TranscriptGuard.stockOnly("Să vă mulțumim pentru vizionare!"))
        XCTAssertTrue(TranscriptGuard.stockOnly("Sous-titrage Société Radio-Canada"))
        XCTAssertFalse(TranscriptGuard.stockOnly("Thank you, that works."))
        XCTAssertFalse(TranscriptGuard.stockOnly("Mulțumesc."))
        XCTAssertFalse(TranscriptGuard.stockOnly(""))
    }

    func testASignOffAtTheEndIsCut() {
        let c = TranscriptGuard.cutStockTail("Run the tests once the app is up. Thank you.")
        XCTAssertEqual(c?.kept, "Run the tests once the app is up.")
        XCTAssertEqual(c?.cut, "Thank you.")
        // Glued to the sentence before it, as two windows join.
        XCTAssertEqual(TranscriptGuard.cutStockTail("Sunt lipit îndrealtul.Să vă mulțumim pentru vizionare!")?.kept,
                       "Sunt lipit îndrealtul.")
        // Two of them.
        XCTAssertEqual(TranscriptGuard.cutStockTail("Gata. Thank you. Thanks for watching!")?.kept, "Gata.")
        // A take that opens with punctuation: the cut is where the sentence ends.
        let lead = TranscriptGuard.cutStockTail("…Bine. Thank you.")
        XCTAssertEqual(lead?.kept, "…Bine.")
        XCTAssertEqual(lead?.cut, "Thank you.")
        XCTAssertEqual(TranscriptGuard.cutStockTail("?a b. Thank you.")?.kept, "?a b.")
    }

    func testWhatIsNotASignOffStays() {
        XCTAssertNil(TranscriptGuard.cutStockTail("Thank you."))                      // nothing left in front
        XCTAssertNil(TranscriptGuard.cutStockTail("Say thank you to the reviewer."))  // inside a sentence
        XCTAssertNil(TranscriptGuard.cutStockTail("Fix it. Thank you, Claude."))      // more than the phrase
        XCTAssertNil(TranscriptGuard.cutStockTail("Fix it thank you"))                // no sentence boundary
    }

    func testTheTimedWordsLoseTheSignOffToo() {
        func w(_ t: String, _ s: Double) -> TimedWord { TimedWord(text: t, start: s, end: s + 0.3, isSpacing: false) }
        var r = local("Push it. Thank you.")
        r.words = [w("Push", 0), w(" it.", 0.4), w(" Thank", 29.6), w(" you.", 29.8)]
        XCTAssertEqual(TranscriptGuard.cutStockTail(&r), "Thank you.")
        XCTAssertEqual(r.text, "Push it.")
        XCTAssertEqual(r.stockCut, "Thank you.")
        XCTAssertEqual(r.words?.map(\.text).joined(), "Push it.")
        // An untimed chunk keeps its timings and loses only the phrase.
        var u = local("Push it. Thank you.")
        u.words = [TimedWord(text: "Push it. Thank you.", start: 0, end: 30, isSpacing: false, untimed: true)]
        _ = TranscriptGuard.cutStockTail(&u)
        XCTAssertEqual(u.words?.map(\.text), ["Push it."])
    }
}
