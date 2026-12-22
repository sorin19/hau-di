import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HauDiCore

final class HotkeyTests: XCTestCase {
    func testPressedKeysFromFlags() {
        XCTAssertEqual(ModifierKey.pressedKeys(flags: 0x0080_0100), [.function])
        XCTAssertEqual(ModifierKey.pressedKeys(flags: 0x0008_0000 | 0x40), [.rightOption])
        XCTAssertEqual(ModifierKey.pressedKeys(flags: 0x0010_0000 | 0x08 | 0x0008_0000 | 0x20), [.leftCommand, .leftOption])
        // Family bit without a side bit: we infer the side from the event's keyCode.
        XCTAssertEqual(ModifierKey.pressedKeys(flags: 0x0008_0000, changedKeyCode: 61), [.rightOption])
        XCTAssertEqual(ModifierKey.pressedKeys(flags: 0x0004_0000), [.leftControl])
        // A side bit left without an active family -> ignored.
        XCTAssertEqual(ModifierKey.pressedKeys(flags: 0x40), [])
        XCTAssertEqual(ModifierKey.pressedKeys(flags: 0x100), [])
    }

    func testPushToTalk() {
        var sm = HotkeyStateMachine(hotkey: .fn)
        XCTAssertEqual(sm.modifiersChanged([.function], at: 0), [.pressBegan])
        XCTAssertEqual(sm.modifiersChanged([], at: 1.2), [.pressEnded])
        XCTAssertEqual(sm.state, .idle)
    }

    func testDoubleTapHandsFree() {
        var sm = HotkeyStateMachine(hotkey: .fn)
        XCTAssertEqual(sm.modifiersChanged([.function], at: 0), [.pressBegan])
        XCTAssertEqual(sm.modifiersChanged([], at: 0.1), [.tapped])
        XCTAssertEqual(sm.modifiersChanged([.function], at: 0.3), [.handsFreeStarted])
        XCTAssertEqual(sm.modifiersChanged([], at: 0.4), [])
        XCTAssertEqual(sm.state, .handsFree)
        XCTAssertEqual(sm.keyDown(at: 1.0), [])
        XCTAssertEqual(sm.modifiersChanged([.function], at: 3.0), [.handsFreeStopRequested])
        XCTAssertEqual(sm.modifiersChanged([], at: 3.1), [])
        XCTAssertEqual(sm.state, .idle)
    }

    func testSecondTapAfterWindowStartsNormalPress() {
        var sm = HotkeyStateMachine(hotkey: .fn)
        _ = sm.modifiersChanged([.function], at: 0)
        XCTAssertEqual(sm.modifiersChanged([], at: 0.1), [.tapped])
        XCTAssertEqual(sm.modifiersChanged([.function], at: 1.0), [.pressBegan])
    }

    func testHandsFreeDisabled() {
        var sm = HotkeyStateMachine(hotkey: .fn, handsFreeEnabled: false)
        _ = sm.modifiersChanged([.function], at: 0)
        XCTAssertEqual(sm.modifiersChanged([], at: 0.1), [.tapped])
        XCTAssertEqual(sm.state, .idle)
        XCTAssertEqual(sm.modifiersChanged([.function], at: 0.2), [.pressBegan])
    }

    func testLockKeyGoesHandsFree() {
        // Holding the combination, Space: the recording goes on after letting go; the combination again stops it.
        var sm = HotkeyStateMachine(hotkey: .fn, lockKeyCode: LockKey.space.keyCode)
        XCTAssertEqual(sm.modifiersChanged([.function], at: 0), [.pressBegan])
        XCTAssertEqual(sm.keyDown(at: 0.6, keyCode: 49), [.lockedHandsFree], "within the shortcut window too")
        XCTAssertEqual(sm.state, .handsFreeHeld)
        XCTAssertEqual(sm.modifiersChanged([], at: 2), [], "letting go doesn't stop it")
        XCTAssertEqual(sm.state, .handsFree)
        XCTAssertEqual(sm.keyDown(at: 30, keyCode: 49), [], "while hands-free, Space types as usual")
        XCTAssertEqual(sm.modifiersChanged([.function], at: 240), [.handsFreeStopRequested])
        XCTAssertEqual(sm.modifiersChanged([], at: 240.1), [])
        XCTAssertEqual(sm.state, .idle)

        // Late in a long hold too.
        XCTAssertEqual(sm.modifiersChanged([.function], at: 300), [.pressBegan])
        XCTAssertEqual(sm.keyDown(at: 340, keyCode: 49), [.lockedHandsFree])
    }

    func testOtherKeysStillAbortWithALockKey() {
        var sm = HotkeyStateMachine(hotkey: .fn, lockKeyCode: LockKey.space.keyCode)
        _ = sm.modifiersChanged([.function], at: 0)
        XCTAssertEqual(sm.keyDown(at: 0.2, keyCode: 126), [.pressAborted], "fn + ↑ is still a shortcut")

        // Without a lock key, Space early on is a shortcut, as before.
        var off = HotkeyStateMachine(hotkey: .fn, lockKeyCode: LockKey.off.keyCode)
        _ = off.modifiersChanged([.function], at: 0)
        XCTAssertEqual(off.keyDown(at: 0.2, keyCode: 49), [.pressAborted])

        // The lock key does nothing when nothing is held.
        var idle = HotkeyStateMachine(hotkey: .fn, lockKeyCode: 49)
        XCTAssertEqual(idle.keyDown(at: 1, keyCode: 49), [])
        XCTAssertEqual(idle.state, .idle)
        XCTAssertEqual(LockKey(rawValue: "tab")?.keyCode, 48)
    }

    func testAbortOnKeyDown() {
        var sm = HotkeyStateMachine(hotkey: .fn)
        _ = sm.modifiersChanged([.function], at: 0)
        XCTAssertEqual(sm.keyDown(at: 0.2), [.pressAborted])
        XCTAssertEqual(sm.modifiersChanged([], at: 0.5), [])
        XCTAssertEqual(sm.state, .idle)
        XCTAssertEqual(sm.modifiersChanged([.function], at: 1.0), [.pressBegan])
    }

    func testLongHoldIgnoresOtherKeys() {
        // After 1.5 s of dictation, an extra key or modifier (e.g. to stop the screensaver) no longer cancels it.
        var sm = HotkeyStateMachine(hotkey: .fn)
        XCTAssertEqual(sm.modifiersChanged([.function], at: 0), [.pressBegan])
        XCTAssertEqual(sm.keyDown(at: 1.4), [.pressAborted])
        _ = sm.modifiersChanged([], at: 1.6)
        XCTAssertEqual(sm.modifiersChanged([.function], at: 2), [.pressBegan])
        XCTAssertEqual(sm.keyDown(at: 70), [])
        XCTAssertEqual(sm.modifiersChanged([.function, .leftShift], at: 71), [])
        XCTAssertEqual(sm.modifiersChanged([.function], at: 72), [])
        XCTAssertEqual(sm.modifiersChanged([], at: 80), [.pressEnded])
        XCTAssertEqual(sm.state, .idle)
    }

    func testAbortOnExtraModifier() {
        var sm = HotkeyStateMachine(hotkey: .controlOption)
        XCTAssertEqual(sm.modifiersChanged([.leftControl, .leftOption], at: 0), [.pressBegan])
        XCTAssertEqual(sm.modifiersChanged([.leftControl, .leftOption, .leftCommand], at: 0.5), [.pressAborted])
        XCTAssertEqual(sm.modifiersChanged([.leftControl], at: 0.6), [])
        XCTAssertEqual(sm.modifiersChanged([], at: 0.7), [])
        XCTAssertEqual(sm.state, .idle)
    }

    func testSideAgnosticAndSideSpecific() {
        var agnostic = HotkeyStateMachine(hotkey: .controlOption)
        XCTAssertEqual(agnostic.modifiersChanged([.rightControl, .leftOption], at: 0), [.pressBegan])

        var specific = HotkeyStateMachine(hotkey: .rightOption)
        XCTAssertEqual(specific.modifiersChanged([.leftOption], at: 0), [])
        XCTAssertEqual(specific.modifiersChanged([], at: 0.1), [])
        XCTAssertEqual(specific.modifiersChanged([.rightOption], at: 0.2), [.pressBegan])
    }

    func testPartialReleaseOfChord() {
        var sm = HotkeyStateMachine(hotkey: .controlOption)
        _ = sm.modifiersChanged([.leftControl, .leftOption], at: 0)
        XCTAssertEqual(sm.modifiersChanged([.leftOption], at: 1.0), [.pressEnded])
        XCTAssertEqual(sm.state, .waitingForRelease)
        XCTAssertEqual(sm.modifiersChanged([.leftControl, .leftOption], at: 1.2), [])
        XCTAssertEqual(sm.modifiersChanged([], at: 1.4), [])
        XCTAssertEqual(sm.state, .idle)
    }

    func testOtherModifierHeldDoesNotTrigger() {
        var sm = HotkeyStateMachine(hotkey: .fn)
        XCTAssertEqual(sm.modifiersChanged([.leftShift], at: 0), [])
        XCTAssertEqual(sm.modifiersChanged([.leftShift, .function], at: 0.1), [])
        XCTAssertEqual(sm.state, .idle)
    }

    func testResetDuringHandsFree() {
        var sm = HotkeyStateMachine(hotkey: .fn)
        _ = sm.modifiersChanged([.function], at: 0)
        _ = sm.modifiersChanged([], at: 0.1)
        _ = sm.modifiersChanged([.function], at: 0.2)
        _ = sm.modifiersChanged([], at: 0.3)
        XCTAssertEqual(sm.state, .handsFree)
        sm.reset()
        XCTAssertEqual(sm.state, .idle)
        XCTAssertEqual(sm.modifiersChanged([.function], at: 2), [.pressBegan])
    }

    func testRecordingAndDisplay() {
        XCTAssertFalse(Hotkey.fromRecording([.leftControl, .leftOption]).sideSpecific)
        XCTAssertTrue(Hotkey.fromRecording([.rightOption]).sideSpecific)
        XCTAssertTrue(Hotkey.fromRecording([.function]).sideSpecific)

        var capture = HotkeyCapture()
        XCTAssertNil(capture.update([.leftControl]))
        XCTAssertNil(capture.update([.leftControl, .leftOption]))
        XCTAssertNil(capture.update([.leftOption]))
        XCTAssertEqual(capture.update([]), Hotkey(keys: [.leftControl, .leftOption], sideSpecific: false))
        XCTAssertNil(capture.update([]))

        XCTAssertEqual(Hotkey.fn.displayString, "fn")
        XCTAssertEqual(Hotkey.rightOption.displayString, "Right ⌥")
        XCTAssertEqual(Hotkey.controlOption.displayString, "⌃⌥")
        XCTAssertEqual(Hotkey(keys: [.function, .leftControl], sideSpecific: false).displayString, "fn⌃")
        XCTAssertTrue(Hotkey(keys: [.leftCommand], sideSpecific: false).isRiskySingleModifier)
        XCTAssertFalse(Hotkey.rightOption.isRiskySingleModifier)
        XCTAssertFalse(Hotkey.fn.isRiskySingleModifier)
    }

    func testHotkeyCodable() throws {
        let data = try JSONEncoder().encode(Hotkey.controlOption)
        XCTAssertEqual(try JSONDecoder().decode(Hotkey.self, from: data), Hotkey.controlOption)
    }
}

final class TextProcessingTests: XCTestCase {
    func testCleaner() {
        XCTAssertEqual(TranscriptCleaner.clean("[BLANK_AUDIO]"), "")
        XCTAssertEqual(TranscriptCleaner.clean("  Salut   ce faci?  "), "Salut ce faci?")
        XCTAssertEqual(TranscriptCleaner.clean("(muzică) Bună ziua"), "Bună ziua")
        XCTAssertEqual(TranscriptCleaner.clean("Mulțumim pentru vizionare!"), "")
        XCTAssertEqual(TranscriptCleaner.clean("Thanks for watching."), "")
        XCTAssertEqual(TranscriptCleaner.clean("Mulțumesc."), "Mulțumesc.")
        XCTAssertEqual(TranscriptCleaner.clean("Linia unu\n  linia doi"), "Linia unu\nlinia doi")
        XCTAssertEqual(TranscriptCleaner.clean("Am trimis [anexa] ieri"), "Am trimis [anexa] ieri")
    }

    func testNormalized() {
        XCTAssertEqual(TranscriptCleaner.normalized("Știți, ĂȘTIA!"), "stiti astia")
    }

    func testSmartSpacing() {
        XCTAssertEqual(SmartSpacing.adjust("lume", precedingText: "Salut", followingText: nil), " lume")
        XCTAssertEqual(SmartSpacing.adjust("lume", precedingText: "Salut ", followingText: nil), "lume")
        XCTAssertEqual(SmartSpacing.adjust(", ok", precedingText: "Da", followingText: nil), ", ok")
        XCTAssertEqual(SmartSpacing.adjust("text", precedingText: nil, followingText: nil), "text")
        XCTAssertEqual(SmartSpacing.adjust("text", precedingText: "(", followingText: nil), "text")
        XCTAssertEqual(SmartSpacing.adjust("Apoi", precedingText: "Gata.", followingText: nil), " Apoi")
        XCTAssertEqual(SmartSpacing.adjust("rand", precedingText: "linie\n", followingText: nil), "rand")
        XCTAssertEqual(SmartSpacing.adjust("Merge bine.", precedingText: "Am testat. 👍🏽", followingText: nil), " Merge bine.",
                       "after an emoji, even one with a skin tone")
    }

    func testSmartSpacingInTheMiddleOfAText() {
        func between(_ before: String, _ text: String, _ after: String) -> String {
            before + SmartSpacing.adjust(text, precedingText: before, followingText: after) + after
        }
        XCTAssertEqual(between("Cumpar ", "mere si", "pere."), "Cumpar mere si pere.")
        XCTAssertEqual(between("Cumpar", "mere si", " pere."), "Cumpar mere si pere.")
        XCTAssertEqual(between("Cumpar", "mere", ", apoi plec."), "Cumpar mere, apoi plec.")
        XCTAssertEqual(between("", "Titlu", "\nText"), "Titlu\nText")
        XCTAssertEqual(between("Vin ", "maine", "(poate)"), "Vin maine (poate)")
        // What was dictated already ends where the next word can follow.
        XCTAssertEqual(between("Vezi ", "sectiunea\n", "Final"), "Vezi sectiunea\nFinal")
        XCTAssertEqual(between("Vezi ", "capitolul (", "doi)"), "Vezi capitolul (doi)")
        XCTAssertEqual(between("A zis ", "\"da\"", "si a plecat."), "A zis \"da\" si a plecat.")
        XCTAssertEqual(SmartSpacing.adjust("", precedingText: "a", followingText: "b"), "")
    }

    func testTextBeforeCursorAfterAQuickDictation() {
        let start = Date(timeIntervalSince1970: 1_000)
        let previous = SmartSpacing.Insertion(text: "Vin pe la cinci 🤷", at: start.addingTimeInterval(1.5))
        // This dictation started before the previous one was inserted: its text is added, so the space comes back.
        let read = SmartSpacing.textBeforeCursor(read: "", readAt: start, previous: previous)
        XCTAssertEqual(read, "Vin pe la cinci 🤷")
        XCTAssertEqual(SmartSpacing.adjust("Am uitat cheile 🤦", precedingText: read, followingText: nil), " Am uitat cheile 🤦")
        XCTAssertEqual(SmartSpacing.textBeforeCursor(read: "Salut, ", readAt: start, previous: previous),
                       "Salut, Vin pe la cinci 🤷")
        // Started after it: the field was read with that text in it already.
        XCTAssertEqual(SmartSpacing.textBeforeCursor(read: "cinci 🤷", readAt: start.addingTimeInterval(2), previous: previous),
                       "cinci 🤷")
        // Nothing inserted before, or a field that couldn't be read: unchanged.
        XCTAssertEqual(SmartSpacing.textBeforeCursor(read: "abc", readAt: start, previous: nil), "abc")
        XCTAssertNil(SmartSpacing.textBeforeCursor(read: nil, readAt: start, previous: previous))
    }

    func testAudioAnalysis() {
        XCTAssertFalse(AudioAnalysis.containsSpeech([Float](repeating: 0, count: 16_000)))
        let tone = (0..<16_000).map { Float(sin(Double($0) * 0.05) * 0.1) }
        XCTAssertTrue(AudioAnalysis.containsSpeech(tone))
        XCTAssertEqual(AudioAnalysis.padded([Float](repeating: 0.1, count: 100), trailingSilence: 0.25, minimumDuration: 1.0).count, 16_000)
        XCTAssertEqual(AudioAnalysis.padded([Float](repeating: 0.1, count: 32_000), trailingSilence: 0.25, minimumDuration: 1.0).count, 36_000)
    }

    func testShortAudioStillReachesWhisper() {
        // WhisperKit doesn't decode audio of one second or less. A quick "Da" (half a second pressed), padded the way
        // the engine pads it, must come out longer than that; so must the silence of the warm-ups.
        let clip = Int(AudioAnalysis.whisperClipSeconds * 16_000)
        let quick = AudioAnalysis.padded([Float](repeating: 0.1, count: 8_000), trailingSilence: 0.2,
                                         minimumDuration: AudioAnalysis.shortestForWhisper)
        XCTAssertGreaterThan(quick.count, clip)
        XCTAssertGreaterThan(Int(AudioAnalysis.shortestForWhisper * 16_000), clip)
        // A dictation longer than the minimum only gets its trailing silence.
        let long = AudioAnalysis.padded([Float](repeating: 0.1, count: 48_000), trailingSilence: 0.2,
                                        minimumDuration: AudioAnalysis.shortestForWhisper)
        XCTAssertEqual(long.count, 48_000 + 3_200)
    }

    func testCompressedModelNote() {
        // The compressed model's note says what it costs: it changes words.
        XCTAssertTrue(WhisperModelOption.option(for: "large-v3-v20240930_626MB").note.contains("less accurate"))
    }

    func testSpeechLevelAndSeconds() {
        let rate = 16_000
        func tone(_ seconds: Double, _ amplitude: Float) -> [Float] {
            (0..<Int(seconds * Double(rate))).map { amplitude * Float(sin(Double($0) * 2 * .pi * 220 / Double(rate))) }
        }
        let silence = [Float](repeating: 0, count: rate)
        XCTAssertEqual(AudioAnalysis.speechLevel(silence), AudioAnalysis.silenceThreshold, "silence: the floor")
        XCTAssertEqual(AudioAnalysis.peakWindowRMS(tone(1, 0.1)), 0.1 / Float(2).squareRoot(), accuracy: 0.002)

        // 2 s of speech (a 220 Hz tone, RMS ~0.07) and 1 s of silence.
        let recording = tone(2, 0.1) + silence
        let level = AudioAnalysis.speechLevel(recording)
        XCTAssertEqual(level, 0.3 * 0.1 / Float(2).squareRoot(), accuracy: 0.002)
        XCTAssertEqual(AudioAnalysis.speechSeconds(recording, level: level), 2, accuracy: 0.04)

        // A loud click (20 ms) in a second of silence is not speech.
        var click = silence
        for index in 8_000..<8_320 { click[index] = 0.5 }
        XCTAssertLessThan(AudioAnalysis.speechSeconds(click, level: level), 0.1)

        // A steady hum 20 dB under the speech doesn't count; a quiet voice (-40 dBFS) in a quiet recording does.
        XCTAssertEqual(AudioAnalysis.speechSeconds(tone(2, 0.01), level: level), 0)
        let quiet = tone(1.5, 0.014) + silence
        XCTAssertEqual(AudioAnalysis.speechSeconds(quiet, level: AudioAnalysis.speechLevel(quiet)), 1.5, accuracy: 0.04)
    }
}

final class CorrectionTests: XCTestCase {
    let config = CorrectionConfig(
        level: .standard,
        dictionary: ["hau-di", "  ", "Kubernetes"],
        snippets: [Snippet(trigger: "semnatura mea", expansion: "Cu bine,\nAna"), Snippet(trigger: "", expansion: "x")],
        customInstructions: "Foloseste virgula Oxford."
    )

    func testSystemPrompt() {
        let prompt = CorrectionPrompt.systemPrompt(config: config)
        XCTAssertTrue(prompt.contains("- hau-di\n- Kubernetes"))
        XCTAssertTrue(prompt.contains("\"semnatura mea\" → \"Cu bine,\nAna\""))
        XCTAssertFalse(prompt.contains("→ \"x\""))
        XCTAssertTrue(prompt.contains("Foloseste virgula Oxford."))
        XCTAssertTrue(prompt.contains("level: STANDARD"))
        XCTAssertTrue(prompt.contains("Use \"\\n\" for line breaks"))
        XCTAssertTrue(prompt.contains("never the cedilla forms"))
        let minimal = CorrectionPrompt.systemPrompt(config: CorrectionConfig(level: .minimal))
        XCTAssertTrue(minimal.contains("level: MINIMAL"))
        XCTAssertFalse(minimal.contains("User dictionary"))
        XCTAssertFalse(minimal.contains("Voice snippets"))
    }

    func testEmojiCommand() throws {
        // A dictation command: in the prompt at every level of correction, with or without diacritics.
        for level in [CorrectionLevel.minimal, .standard, .polished] {
            for useDiacritics in [true, false] {
                let prompt = CorrectionPrompt.systemPrompt(config: CorrectionConfig(level: level, useDiacritics: useDiacritics))
                let commands = try XCTUnwrap(prompt.range(of: "## Dictation commands"))
                let context = try XCTUnwrap(prompt.range(of: "## Context"))
                let section = prompt[commands.upperBound..<context.lowerBound]
                XCTAssertTrue(section.contains("explicitly asks for an emoji"), "\(level), diacritics: \(useDiacritics)")
                XCTAssertTrue(section.contains("\"emoji cu facepalm\" → \"🤦\""))
                XCTAssertTrue(section.contains("Never add an emoji the user did not ask for"))
            }
        }
        // The emoji reach the API intact.
        let (body, _) = ClaudeCorrector.buildRequest(transcript: "salut", context: nil, config: config,
                                                     options: ClaudeOptions(model: "claude-opus-5-5"), useFastMode: false)
        let json = try JSONSerialization.jsonObject(with: try AnthropicClient.encode(body)) as? [String: Any]
        let system = try XCTUnwrap((json?["system"] as? [[String: Any]])?.first?["text"] as? String)
        XCTAssertTrue(system.contains("→ \"🤦\"") && system.contains("→ \"😭\"") && system.contains("→ \"🤷\""))
    }

    func testDiacriticsSetting() {
        let with = CorrectionPrompt.systemPrompt(config: CorrectionConfig())
        XCTAssertTrue(with.contains("must use correct diacritics"))
        XCTAssertFalse(with.contains("WITHOUT diacritics"))
        let without = CorrectionPrompt.systemPrompt(config: CorrectionConfig(useDiacritics: false))
        XCTAssertTrue(without.contains("The user writes WITHOUT diacritics"))
        XCTAssertFalse(without.contains("must use correct diacritics"))
        XCTAssertTrue(without.contains("## Language\n- The user dictates in Romanian"))
        XCTAssertTrue(without.contains("## Text correction"))
        XCTAssertFalse(without.contains("\n\n\n"))
    }

    func testStripDiacritics() {
        XCTAssertEqual(Diacritics.strip("Știința și țara: ăâî ĂÂÎ ȘȚ ş ţ Ş Ţ"), "Stiinta si tara: aai AAI ST s t S T")
        XCTAssertEqual(Diacritics.strip("café, naïve, Ærø, straße"), "cafe, naive, Ærø, straße")
        XCTAssertEqual(Diacritics.strip("❤️ 👍🏽 ok"), "❤️ 👍🏽 ok")
        XCTAssertEqual(Diacritics.strip("fara diacritice"), "fara diacritice")
    }

    func testUserMessage() {
        let context = CorrectionContext(appName: "Slack", bundleID: "com.tinyspeck.slackmacgap", windowTitle: "general",
                                        textBeforeCursor: "Ne vedem la", textAfterCursor: "langa gara.",
                                        date: Date(timeIntervalSince1970: 1_795_000_000))
        let message = CorrectionPrompt.userMessage(transcript: "salut ce faci", context: context)
        XCTAssertTrue(message.contains("Active app: Slack (com.tinyspeck.slackmacgap)"))
        XCTAssertTrue(message.contains("Window title: general"))
        XCTAssertFalse(message.contains("language"))
        XCTAssertTrue(message.contains("<transcript>\nsalut ce faci\n</transcript>"))
        XCTAssertTrue(message.contains("right before the cursor:\n\"\"\"\nNe vedem la\n\"\"\"\n"))
        XCTAssertTrue(message.contains("right after the cursor:\n\"\"\"\nlanga gara.\n\"\"\"\n</context>"))
        // Nothing but spaces on a side: that side is left out.
        let blank = CorrectionPrompt.userMessage(transcript: "x", context: CorrectionContext(textBeforeCursor: "\n ", textAfterCursor: ""))
        XCTAssertFalse(blank.contains("the cursor"))
        XCTAssertTrue(message.hasPrefix("<context>\nDate: "))
        XCTAssertEqual(CorrectionPrompt.userMessage(transcript: "x", context: nil), "<transcript>\nx\n</transcript>")
    }

    func testBuildRequestOpus() throws {
        let options = ClaudeOptions(model: "claude-opus-5-5", effort: .low, fastMode: true, timeout: 10)
        let (body, betas) = ClaudeCorrector.buildRequest(transcript: "salut", context: nil, config: config, options: options, useFastMode: true)
        XCTAssertEqual(body.model, "claude-opus-5-5")
        XCTAssertEqual(body.fallbacks, "default")
        XCTAssertEqual(body.speed, "fast")
        XCTAssertEqual(betas, ["server-side-fallback-2026-07-01"])

        let json = try XCTUnwrap(String(data: try AnthropicClient.encode(body), encoding: .utf8))
        XCTAssertTrue(json.contains("\"max_tokens\":2058"))
        XCTAssertTrue(json.contains("\"output_config\":{\"effort\":\"low\",\"format\":{\"schema\":"))
        XCTAssertTrue(json.contains("\"type\":\"json_schema\""))
        XCTAssertTrue(json.contains("\"additionalProperties\":false"))
        XCTAssertTrue(json.contains("\"fallbacks\":\"default\""))
        XCTAssertFalse(json.contains("temperature"))
        XCTAssertFalse(json.contains("thinking"))
    }

    func testPromptCacheLifetimes() throws {
        func system(_ cache: PromptCache) throws -> String {
            let (body, _) = ClaudeCorrector.buildRequest(transcript: "salut", context: nil, config: config,
                                                         options: ClaudeOptions(promptCache: cache), useFastMode: false)
            return try XCTUnwrap(String(data: try JSONEncoder().encode(body.system[0].cacheControl), encoding: .utf8))
        }
        XCTAssertEqual(try system(.off), "null")
        XCTAssertEqual(try system(.fiveMinutes), #"{"type":"ephemeral"}"#)
        XCTAssertTrue(try system(.oneHour).contains(#""ttl":"1h""#))
        XCTAssertEqual(ClaudeOptions().promptCache, .oneHour)

        // Without caching, the request doesn't mention it at all.
        let (body, _) = ClaudeCorrector.buildRequest(transcript: "salut", context: nil, config: config,
                                                     options: ClaudeOptions(promptCache: .off), useFastMode: false)
        let json = try XCTUnwrap(String(data: try AnthropicClient.encode(body), encoding: .utf8))
        XCTAssertFalse(json.contains("cache_control"))
    }

    func testBuildRequestHaiku() throws {
        let options = ClaudeOptions(model: "claude-haiku-5-5", effort: .low, fastMode: true, timeout: 10)
        let (body, betas) = ClaudeCorrector.buildRequest(transcript: "salut", context: nil, config: config, options: options, useFastMode: true)
        XCTAssertNil(body.fallbacks)
        XCTAssertNil(body.speed)
        XCTAssertEqual(betas, [])
        let json = try XCTUnwrap(String(data: try AnthropicClient.encode(body), encoding: .utf8))
        XCTAssertFalse(json.contains("fallbacks"))
        XCTAssertFalse(json.contains("speed"))
    }

    func testParseResponse() throws {
        let payload = """
        {"id":"msg_1","type":"message","role":"assistant","model":"claude-opus-5-5",
         "content":[{"type":"thinking","thinking":"","signature":"abc"},{"type":"text","text":"{\\"text\\": \\"Salut, ce faci?\\"}"}],
         "stop_reason":"end_turn","usage":{"input_tokens":1200,"output_tokens":20,"cache_read_input_tokens":1100}}
        """
        let response = try JSONDecoder().decode(MessagesResponse.self, from: Data(payload.utf8))
        XCTAssertEqual(try ClaudeCorrector.parse(response, transcript: "salut ce faci"), "Salut, ce faci?")
        XCTAssertEqual(response.usage?.cacheReadInputTokens, 1100)
    }

    func testParseFallbackBlocks() throws {
        let payload = """
        {"model":"claude-opus-4-8","content":[{"type":"fallback","from":{"model":"claude-opus-5-5"},"to":{"model":"claude-opus-4-8"}},
         {"type":"text","text":"{\\"text\\":\\"ok\\"}"}],"stop_reason":"end_turn"}
        """
        let response = try JSONDecoder().decode(MessagesResponse.self, from: Data(payload.utf8))
        XCTAssertEqual(try ClaudeCorrector.parse(response, transcript: "ok"), "ok")
    }

    func testParseErrors() throws {
        func response(_ text: String, stop: String = "end_turn") throws -> MessagesResponse {
            let escaped = text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            let json = "{\"content\":[{\"type\":\"text\",\"text\":\"\(escaped)\"}],\"stop_reason\":\"\(stop)\"}"
            return try JSONDecoder().decode(MessagesResponse.self, from: Data(json.utf8))
        }
        XCTAssertThrowsError(try ClaudeCorrector.parse(try response("{\"text\":\"x\"}", stop: "refusal"), transcript: "x")) {
            XCTAssertEqual($0 as? AnthropicError, .refused)
        }
        XCTAssertThrowsError(try ClaudeCorrector.parse(try response("{\"text\":\"x", stop: "max_tokens"), transcript: "x")) {
            XCTAssertEqual($0 as? AnthropicError, .truncated)
        }
        XCTAssertThrowsError(try ClaudeCorrector.parse(try response("Iata textul corectat"), transcript: "x"))
        let long = String(repeating: "raspuns ", count: 100)
        XCTAssertThrowsError(try ClaudeCorrector.parse(try response("{\"text\":\"\(long)\"}"), transcript: "ce e un api"))
        XCTAssertEqual(try ClaudeCorrector.parse(try response("{\"text\":\"\"}"), transcript: "ăăă"), "")
    }
}

// MARK: - Client with a mock URLProtocol (no network)

final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest, Data?) -> (Int, Data))?
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var lastBody: Data?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                data.append(buffer, count: read)
            }
            stream.close()
            body = data
        }
        Self.lastRequest = request
        Self.lastBody = body
        let (status, data) = Self.handler?(request, body) ?? (500, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["content-type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class ClientTests: XCTestCase {
    func makeCorrector() -> ClaudeCorrector {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return ClaudeCorrector(client: AnthropicClient(baseURL: URL(string: "https://api.anthropic.com")!, session: session))
    }

    func testRoundTrip() async throws {
        MockURLProtocol.handler = { _, _ in
            (200, Data(#"{"model":"claude-opus-5-5","content":[{"type":"text","text":"{\"text\":\"Bună ziua!\"}"}],"stop_reason":"end_turn","usage":{"input_tokens":10,"output_tokens":5}}"#.utf8))
        }
        let outcome = try await makeCorrector().correct(
            transcript: "buna ziua", context: CorrectionContext(appName: "Notes"), config: CorrectionConfig(),
            options: ClaudeOptions(model: "claude-opus-5-5", effort: .low, fastMode: false, timeout: 10), apiKey: " sk-test ")
        XCTAssertEqual(outcome.text, "Bună ziua!")
        XCTAssertEqual(outcome.servedBy, "claude-opus-5-5")
        XCTAssertEqual(outcome.usage?.model, "claude-opus-5-5")
        let expected: Double = (10.0 * 4.0 + 5.0 * 20.0) / 1_000_000.0
        XCTAssertEqual(outcome.usage?.costUSD ?? 0, expected, accuracy: 1e-12)

        let request = try XCTUnwrap(MockURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "sk-test")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
        let body = try XCTUnwrap(MockURLProtocol.lastBody)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(object["model"] as? String, "claude-opus-5-5")
        XCTAssertNil(object["speed"])
    }

    func testHTTPErrorMapping() async throws {
        MockURLProtocol.handler = { _, _ in
            (401, Data(#"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#.utf8))
        }
        do {
            _ = try await makeCorrector().correct(transcript: "x", context: nil, config: CorrectionConfig(),
                                                  options: ClaudeOptions(), apiKey: "bad")
            XCTFail("should have thrown")
        } catch let error as AnthropicError {
            XCTAssertEqual(error, .http(status: 401, type: "authentication_error", message: "invalid x-api-key"))
            XCTAssertEqual(error.errorDescription, "Invalid API key (401).")
        }
    }

    func testFastModeFallsBackOn429() async throws {
        var calls = 0
        MockURLProtocol.handler = { _, body in
            calls += 1
            let json = (try? JSONSerialization.jsonObject(with: body ?? Data())) as? [String: Any]
            if json?["speed"] as? String == "fast" {
                return (429, Data(#"{"type":"error","error":{"type":"rate_limit_error","message":"slow down"}}"#.utf8))
            }
            return (200, Data(#"{"content":[{"type":"text","text":"{\"text\":\"ok\"}"}],"stop_reason":"end_turn"}"#.utf8))
        }
        let outcome = try await makeCorrector().correct(transcript: "ok", context: nil, config: CorrectionConfig(),
                                                        options: ClaudeOptions(model: "claude-opus-5-5", effort: .low, fastMode: true, timeout: 10),
                                                        apiKey: "k")
        XCTAssertEqual(outcome.text, "ok")
        XCTAssertEqual(calls, 2)
    }

    func testRejectedOutputStillReportsCost() async throws {
        MockURLProtocol.handler = { _, _ in
            (200, Data(#"{"model":"claude-haiku-5-5","content":[{"type":"text","text":"nu e json"}],"stop_reason":"end_turn","usage":{"input_tokens":2000,"output_tokens":40}}"#.utf8))
        }
        do {
            _ = try await makeCorrector().correct(transcript: "x", context: nil, config: CorrectionConfig(),
                                                  options: ClaudeOptions(model: "claude-haiku-5-5"), apiKey: "k")
            XCTFail("should have thrown")
        } catch let error as CorrectionError {
            XCTAssertEqual(error.usage?.model, "claude-haiku-5-5")
            let expected: Double = (2000.0 * 0.10 + 40.0 * 0.50) / 1_000_000.0
            XCTAssertEqual(error.usage?.costUSD ?? 0, expected, accuracy: 1e-12)
            XCTAssertEqual(error.errorDescription, AnthropicError.invalidOutput("JSON does not match the schema").errorDescription)
        }
    }

    func testMissingKey() async {
        do {
            _ = try await makeCorrector().correct(transcript: "x", context: nil, config: CorrectionConfig(), options: ClaudeOptions(), apiKey: "  ")
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual(error as? AnthropicError, .missingAPIKey)
        }
    }
}

final class HistoryTests: XCTestCase {
    var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("hau-di-history-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func entry(_ text: String, _ date: Date, cost: Bool = true) -> HistoryEntry {
        let usage = cost ? CorrectionUsage(model: "claude-opus-5-5", inputTokens: 1000, outputTokens: 100,
                                           cacheReadTokens: 1200, cacheWriteTokens: 0, fastMode: false) : nil
        return HistoryEntry(date: date, appName: "App", rawText: "raw " + text, finalText: text, engine: "whisper",
                            correctedBy: cost ? "claude-opus-5-5" : nil, audioDuration: 2, transcriptionTime: 0.3,
                            correctionTime: cost ? 1.2 : nil, note: nil, usage: usage)
    }

    func testAppendReloadNewestFirst() {
        let url = directory.appendingPathComponent("history.jsonl")
        let now = Date(timeIntervalSince1970: 1_795_000_000)
        let store = HistoryStore(fileURL: url)
        store.append(entry("a", now.addingTimeInterval(-300)))
        store.append(entry("b", now.addingTimeInterval(-200)))
        store.append(entry("c", now.addingTimeInterval(-100)))
        XCTAssertEqual(store.load().map(\.finalText), ["c", "b", "a"])
        let reloaded = HistoryStore(fileURL: url).load()
        XCTAssertEqual(reloaded.map(\.finalText), ["c", "b", "a"])
        XCTAssertEqual(reloaded.first?.usage?.model, "claude-opus-5-5")
        XCTAssertEqual(reloaded.first?.costUSD ?? 0, 0.00624, accuracy: 1e-9)
        let lines = (try? String(contentsOf: url, encoding: .utf8))?.split(separator: "\n") ?? []
        XCTAssertEqual(lines.count, 3)
    }

    func testKeepsEverythingByDefaultAndDeletesOlderOnRequest() {
        let url = directory.appendingPathComponent("history.jsonl")
        let now = Date(timeIntervalSince1970: 1_795_000_000)
        let day: TimeInterval = 86_400
        let store = HistoryStore(fileURL: url)
        store.append(entry("de un an", now.addingTimeInterval(-400 * day)))
        store.append(entry("de patru luni", now.addingTimeInterval(-120 * day)))
        store.append(entry("recent", now.addingTimeInterval(-10 * day)))
        XCTAssertEqual(HistoryStore(fileURL: url).load().count, 3, "nothing is deleted on its own")
        XCTAssertEqual(store.removeOlder(than: now.addingTimeInterval(-90 * day)).map(\.finalText), ["recent"])
        XCTAssertEqual(HistoryStore(fileURL: url).load().map(\.finalText), ["recent"])
        XCTAssertEqual(store.removeOlder(than: now.addingTimeInterval(-90 * day)).count, 1, "nothing more to delete")
    }

    func testCorruptLineIgnoredRemoveAndClear() throws {
        let url = directory.appendingPathComponent("history.jsonl")
        let now = Date(timeIntervalSince1970: 1_795_000_000)
        let store = HistoryStore(fileURL: url)
        let keep = entry("pastrat", now)
        store.append(keep)
        let handle = try FileHandle(forWritingTo: url)
        _ = try handle.seekToEnd()
        try handle.write(contentsOf: Data("{rupt\n".utf8))
        try handle.close()
        let fresh = HistoryStore(fileURL: url)
        XCTAssertEqual(fresh.load().map(\.finalText), ["pastrat"])
        fresh.append(entry("al doilea", now.addingTimeInterval(1)))
        XCTAssertEqual(fresh.remove(id: keep.id).map(\.finalText), ["al doilea"])
        fresh.clear()
        XCTAssertTrue(HistoryStore(fileURL: url).load().isEmpty)
    }

    func testSummaryBetweenAndCSV() {
        let now = Date(timeIntervalSince1970: 1_795_000_000)
        let entries = [entry("unu", now), entry("doi, \"trei\"", now.addingTimeInterval(-3600)),
                       entry("fara AI", now.addingTimeInterval(-7200), cost: false)]
        let lastHour = entries.between(now.addingTimeInterval(-3600), now)
        XCTAssertEqual(lastHour.count, 2)
        let summary = HistorySummary(entries: entries)
        XCTAssertEqual(summary.count, 3)
        XCTAssertEqual(summary.correctedCount, 2)
        XCTAssertEqual(summary.totalCostUSD, 0.01248, accuracy: 1e-9)
        XCTAssertEqual(summary.averageCostUSD ?? 0, 0.00624, accuracy: 1e-9)
        XCTAssertEqual(summary.inputTokens, 4400)
        let csv = HistoryCSV.make(entries)
        XCTAssertTrue(csv.hasPrefix("date,app,window,model,cost_usd,input_tokens,cache_read_tokens,cache_write_tokens,"
            + "output_tokens,fast_mode,audio_s,transcription_s,correction_s,engine,raw_text,final_text,note\n"))
        XCTAssertTrue(csv.contains("\"doi, \"\"trei\"\"\""))
        XCTAssertTrue(csv.contains(",claude-opus-5-5,0.006240,1000,1200,0,100,no,"))
        XCTAssertEqual(csv.split(separator: "\n").count, 4)
    }

    func testExportFileName() {
        let utc = TimeZone(identifier: "UTC")!
        let first = Date(timeIntervalSince1970: 1_740_906_900)   // 2025-03-02 09:15:00 UTC
        let last = Date(timeIntervalSince1970: 1_741_111_629)    // 2025-03-04 18:07:09 UTC
        // The last dictation to the second: an export after new dictations gets its own name.
        XCTAssertEqual(HistoryCSV.fileName(dates: [last, first], app: nil, timeZone: utc),
                       "hau-di-history-2025-03-02_2025-03-04-18-07-09.csv")
        XCTAssertNotEqual(HistoryCSV.fileName(dates: [first, last.addingTimeInterval(1)], app: nil, timeZone: utc),
                          HistoryCSV.fileName(dates: [first, last], app: nil, timeZone: utc))
        // The chosen app, without characters a file name can't hold.
        XCTAssertEqual(HistoryCSV.fileName(dates: [first], app: "Notes/Work", timeZone: utc),
                       "hau-di-history-Notes-Work-2025-03-02_2025-03-02-09-15-00.csv")
        // Nothing to export: the current moment.
        XCTAssertEqual(HistoryCSV.fileName(dates: [], app: nil, now: last, timeZone: utc),
                       "hau-di-history-2025-03-04_2025-03-04-18-07-09.csv")
    }
}

final class HistoryRangeTests: XCTestCase {
    func testRanges() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let now = formatter.date(from: "2026-11-21 15:30:00")!
        func check(_ range: HistoryRange, _ from: String, _ to: String) {
            let dates = range.dates(now: now, calendar: calendar)
            XCTAssertEqual(formatter.string(from: dates.from), from, range.title)
            XCTAssertEqual(formatter.string(from: dates.to), to, range.title)
        }
        // 21.11.2026 is a Saturday; the week starts on Monday, 16.11, however the calendar is set up.
        calendar.firstWeekday = 1
        check(.today, "2026-11-21 00:00:00", "2026-11-21 23:59:59")
        check(.thisWeek, "2026-11-16 00:00:00", "2026-11-21 23:59:59")
        check(.thisMonth, "2026-11-01 00:00:00", "2026-11-21 23:59:59")
        XCTAssertEqual(HistoryRange.all.dates(now: now, calendar: calendar).from, .distantPast)
        XCTAssertEqual(HistoryRange.all.dates(now: now, calendar: calendar).to, .distantFuture)
        XCTAssertEqual(HistoryRange.allCases.map(\.title),
                       ["Today", "This week", "This month", "Last month", "Last 3 months", "This year", "All time"])
        // Sunday belongs to the week that started on Monday; Monday is the very start of it.
        let sunday = formatter.date(from: "2026-11-22 10:00:00")!
        XCTAssertEqual(formatter.string(from: HistoryRange.thisWeek.dates(now: sunday, calendar: calendar).from), "2026-11-16 00:00:00")
        let monday = formatter.date(from: "2026-11-23 08:00:00")!
        XCTAssertEqual(formatter.string(from: HistoryRange.thisWeek.dates(now: monday, calendar: calendar).from), "2026-11-23 00:00:00")
    }
}

final class PricingTests: XCTestCase {
    func testCosts() {
        let opus = CorrectionUsage(model: "claude-opus-5-5", inputTokens: 1000, outputTokens: 100,
                                   cacheReadTokens: 1200, cacheWriteTokens: 0, fastMode: false)
        XCTAssertEqual(opus.costUSD ?? 0, 0.00624, accuracy: 1e-12)
        let fast = CorrectionUsage(model: "claude-opus-5-5", inputTokens: 1000, outputTokens: 100,
                                   cacheReadTokens: 1200, cacheWriteTokens: 0, fastMode: true)
        XCTAssertEqual(fast.costUSD ?? 0, 0.01248, accuracy: 1e-12)
        let haiku = CorrectionUsage(model: "claude-haiku-5-5", inputTokens: 500, outputTokens: 50,
                                    cacheReadTokens: 0, cacheWriteTokens: 1500, fastMode: false)
        XCTAssertEqual(haiku.costUSD ?? 0, 0.0002625, accuracy: 1e-12)
        let haikuLong = CorrectionUsage(model: "claude-haiku-5-5", inputTokens: 150_000, outputTokens: 0,
                                        cacheReadTokens: 0, cacheWriteTokens: 0, fastMode: false)
        XCTAssertEqual(haikuLong.costUSD ?? 0, 0.075, accuracy: 1e-12)
        let sonnet = CorrectionUsage(model: "claude-sonnet-5-5", inputTokens: 100, outputTokens: 10,
                                     cacheReadTokens: 1000, cacheWriteTokens: 200, fastMode: false)
        let sonnetExpected: Double = (100.0 * 2.0 + 10.0 * 10.0 + 1000.0 * 0.10 + 200.0 * 2.5) / 1_000_000.0
        XCTAssertEqual(sonnet.costUSD ?? 0, sonnetExpected, accuracy: 1e-12)
        XCTAssertNil(CorrectionUsage(model: "claude-necunoscut", inputTokens: 1, outputTokens: 1, cacheReadTokens: 0,
                                     cacheWriteTokens: 0, fastMode: false).costUSD)
    }

    func testOneHourCacheWritesCostMore() throws {
        // 1,000 tokens written on Opus 5.5: $5 per million for 5 minutes, $8 for an hour, double in fast mode.
        func usage(_ breakdown: String, speed: String = "standard") throws -> CorrectionUsage {
            let json = #"{"model":"claude-opus-5-5","content":[],"stop_reason":"end_turn","usage":{"input_tokens":0,"output_tokens":0,"cache_read_input_tokens":0,"cache_creation_input_tokens":1000,"speed":"\#(speed)"\#(breakdown)}}"#
            let response = try JSONDecoder().decode(MessagesResponse.self, from: Data(json.utf8))
            return try XCTUnwrap(CorrectionUsage.from(response: response, requestedModel: "x", fastRequested: false))
        }
        let hour = #","cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":1000}"#
        XCTAssertEqual(try usage(hour).costUSD ?? 0, 0.008, accuracy: 1e-12)
        XCTAssertEqual(try usage(hour, speed: "fast").costUSD ?? 0, 0.016, accuracy: 1e-12)
        XCTAssertEqual(try usage(hour).cacheWriteTokens, 1000)
        XCTAssertEqual(try usage(#","cache_creation":{"ephemeral_5m_input_tokens":1000,"ephemeral_1h_input_tokens":0}"#).costUSD ?? 0,
                       0.005, accuracy: 1e-12)
        XCTAssertEqual(try usage("").costUSD ?? 0, 0.005, accuracy: 1e-12)
        // A long prompt on Haiku 5.5 has its own input price, and so its own price for an hour.
        XCTAssertEqual(PriceList.bundled.pricing(for: "claude-haiku-5-5", promptTokens: 100_001)?.cacheWrite1h, 1)
    }

    func testModelMatching() {
        XCTAssertEqual(PriceList.bundled.pricing(for: "claude-opus-5-5")?.input, 4)
        XCTAssertEqual(PriceList.bundled.pricing(for: "claude-opus-5-5-20261101")?.input, 4)
        XCTAssertEqual(PriceList.bundled.pricing(for: "claude-opus-5")?.input, 5)
        XCTAssertEqual(PriceList.bundled.pricing(for: "claude-sonnet-5")?.cacheRead, 0.20)
        XCTAssertNil(PriceList.bundled.pricing(for: "claude-opus-5-50"))
        XCTAssertNil(PriceList.bundled.pricing(for: "claude-opus-5-6"))
        XCTAssertEqual(PriceList.bundled.pricing(for: "claude-opus-5-20261101")?.input, 5)
        XCTAssertEqual(ClaudeModels.displayName(for: "claude-haiku-5-5"), "Haiku 5.5")
        XCTAssertEqual(ClaudeModels.displayName(for: "claude-opus-4-8"), "Opus 4.8")
        // All the models in /v1/models (November 2026) have a price, including those with a date suffix.
        XCTAssertEqual(PriceList.bundled.pricing(for: "claude-opus-4-5-20251101")?.input, 5)
        XCTAssertEqual(PriceList.bundled.pricing(for: "claude-haiku-4-5-20251001")?.output, 5)
        XCTAssertEqual(PriceList.bundled.pricing(for: "claude-sonnet-4-5-20250929")?.output, 15)
        XCTAssertEqual(PriceList.bundled.pricing(for: "claude-fable-5-2")?.cacheWrite5m, 10)
        XCTAssertEqual(PriceList.bundled.label(for: "claude-opus-5-5"), "$4 / $20")
        XCTAssertEqual(PriceList.bundled.label(for: "claude-haiku-5-5"), "$0.10 / $0.50")
        XCTAssertNil(PriceList.bundled.label(for: "claude-opus-6"))
    }

    func testUsageFromResponseAndFormat() throws {
        let json = #"{"model":"claude-opus-5-5","content":[],"stop_reason":"end_turn","usage":{"input_tokens":1000,"output_tokens":100,"cache_read_input_tokens":1200,"cache_creation_input_tokens":0,"speed":"fast"}}"#
        let response = try JSONDecoder().decode(MessagesResponse.self, from: Data(json.utf8))
        let usage = try XCTUnwrap(CorrectionUsage.from(response: response, requestedModel: "x", fastRequested: false))
        XCTAssertTrue(usage.fastMode)
        XCTAssertEqual(usage.costUSD ?? 0, 0.01248, accuracy: 1e-12)
        XCTAssertEqual(CostFormat.usd(0.00624), "$0.0062")
        XCTAssertEqual(CostFormat.usd(0.5), "$0.500")
        XCTAssertEqual(CostFormat.usd(12.5), "$12.50")
        XCTAssertEqual(CostFormat.usd(0), "$0")
        // The average next to the totals: always four decimals, no zero before the point.
        XCTAssertEqual(CostFormat.usdAverage(0.0195), "$.0195")
        XCTAssertEqual(CostFormat.usdAverage(0.019_56), "$.0196")
        XCTAssertEqual(CostFormat.usdAverage(0.0041), "$.0041")
        XCTAssertEqual(CostFormat.usdAverage(0.5), "$.5000")
        XCTAssertEqual(CostFormat.usdAverage(1.25), "$1.2500")
        XCTAssertEqual(CostFormat.usdAverage(0), "$.0000")
    }
}

final class LogoGeometryTests: XCTestCase {
    func testArmTipsAreOnTheEllipses() {
        // The parametric angles of the arm tips are consistent with the ellipses.
        for sector in [LogoGeometry.outer, LogoGeometry.hole] {
            XCTAssertEqual(sector.rx * cos(sector.angle), sector.tipX, accuracy: 1.5)
            XCTAssertEqual(sector.ry * sin(sector.angle), sector.tipY, accuracy: 1.5)
        }
    }

    func testStripes() {
        let stripes = LogoGeometry.stripes(count: 19, ratio: 0.3)
        XCTAssertEqual(stripes.count, 19)
        XCTAssertEqual(stripes[9].lowerBound + stripes[9].upperBound, 0, accuracy: 1e-9)  // the middle stripe is centered
        let pitch = stripes[1].lowerBound - stripes[0].lowerBound
        XCTAssertEqual(pitch, LogoGeometry.width / 19, accuracy: 1e-9)
        XCTAssertEqual(stripes[0].upperBound - stripes[0].lowerBound, pitch * 0.3, accuracy: 1e-9)
        XCTAssertTrue(LogoGeometry.stripes(count: 0, ratio: 0.3).isEmpty)
    }

    func testMenuBarPixelGrid() {
        let layout = LogoGeometry.MenuBar.self
        XCTAssertEqual(layout.width, 28.5)
        // On Retina (2x): each stripe is exactly 1 px wide and starts on a whole pixel.
        for stripe in layout.stripes {
            let x = stripe.x * 2
            XCTAssertEqual(x, x.rounded(), accuracy: 1e-6)
            XCTAssertEqual(stripe.width * 2, 1, accuracy: 1e-6)
        }
        XCTAssertEqual(layout.stripes.first!.x, 0.5, accuracy: 1e-6)
        XCTAssertEqual(layout.stripes.last!.x + layout.stripes.last!.width, layout.width - 0.5, accuracy: 1e-6)
        // The rhombus: 17 px at 2x, ~57% of the logo's height, with the 1 pt gap around it.
        XCTAssertEqual(layout.rhombusHeight * 2, 17)
        let logoHeight = LogoGeometry.height * layout.scale
        XCTAssertLessThanOrEqual(logoHeight, layout.height)
        XCTAssertEqual(layout.rhombusHeight / logoHeight, 0.57, accuracy: 0.02)
        XCTAssertEqual((layout.haloScale - 1) * layout.rhombusHeight / 2, 2.0.squareRoot(), accuracy: 1e-9)
    }

    func testRhombusOutline() {
        let curves = LogoGeometry.rhombusCurves
        XCTAssertEqual(curves.count, 19)
        // The outline closes at the start point, and the normalized height is 1.
        XCTAssertEqual(curves.last!.x, LogoGeometry.rhombusStart.x, accuracy: 1e-9)
        XCTAssertEqual(curves.last!.y, LogoGeometry.rhombusStart.y, accuracy: 1e-9)
        let ys = curves.map(\.y)
        XCTAssertEqual(ys.max()! - ys.min()!, 1, accuracy: 1e-3)
        let xs = curves.map(\.x)
        XCTAssertEqual((xs.max()! - xs.min()!) / (ys.max()! - ys.min()!), LogoGeometry.rhombusAspect, accuracy: 0.002)
    }
}

final class BrandToneTests: XCTestCase {
    func testHSLConversion() {
        // hsl(279, 67%, 52%) = rgb(157, 51, 215), the purple from the logo.
        let purple = BrandTone.purple.rgb(onDark: true)
        XCTAssertEqual(purple.r * 255, 157, accuracy: 1)
        XCTAssertEqual(purple.g * 255, 51, accuracy: 1)
        XCTAssertEqual(purple.b * 255, 215, accuracy: 1)
        // On a light background: +16% lightness (gray stays the same).
        let redLight = BrandTone.red.rgb(onDark: false)
        let redDark = BrandTone.red.rgb(onDark: true)
        XCTAssertGreaterThan(redLight.g, redDark.g)
        let grayLight = BrandTone.gray.rgb(onDark: false)
        let grayDark = BrandTone.gray.rgb(onDark: true)
        XCTAssertEqual(grayLight.r, grayDark.r, accuracy: 1e-12)
        // Red (h = 1) stays in the first hue sector.
        XCTAssertGreaterThan(redDark.r, redDark.g)
        XCTAssertGreaterThan(redDark.r, redDark.b)
    }
}

final class CorrectionTimeoutTests: XCTestCase {
    func testShortAndLongDictation() {
        let timeouts = CorrectionTimeouts.defaults
        XCTAssertEqual(timeouts.timeout(forAudio: 1.2), 5)
        XCTAssertEqual(timeouts.timeout(forAudio: 5), 5)
        XCTAssertEqual(timeouts.timeout(forAudio: 5.1), 20)
        XCTAssertEqual(timeouts.timeout(forAudio: 42), 20)
        XCTAssertEqual(timeouts.timeout(forAudio: nil), 20)
        let custom = CorrectionTimeouts(longDictationThreshold: 8, short: 3, long: 20)
        XCTAssertEqual(custom.timeout(forAudio: 7.9), 3)
        XCTAssertEqual(custom.timeout(forAudio: 8.5), 20)
    }
}
