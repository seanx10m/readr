import AVFoundation
import Foundation
import Testing
@testable import ReadrSpeak

@Suite struct InlineMarkdown {
    @Test func stripsMarkersAndRecordsRuns() {
        let (text, runs) = parseInline("Use **bold**, *italic* and `code` here")
        #expect(text == "Use bold, italic and code here")
        #expect(runs.map(\.kind) == [.bold, .italic, .code])
        let ns = text as NSString
        #expect(runs.map { ns.substring(with: $0.range) } == ["bold", "italic", "code"])
    }

    @Test func leavesLoneAndSpacedAsterisksAlone() {
        #expect(parseInline("2 * 3 * 4").text == "2 * 3 * 4")
        #expect(parseInline("a ** b").text == "a ** b")
    }

    @Test func italicNeverCrossesALineBreak() {
        #expect(parseInline("*one\ntwo*").text == "*one\ntwo*")
    }

    @Test func underscoresAreNotEmphasis() {
        #expect(parseInline("users_table and __init__").text == "users_table and __init__")
    }

    @Test func rangesCountUTF16SoEmojiDoNotShiftThem() {
        let (text, runs) = parseInline("\u{1F600} **hi**")
        #expect((text as NSString).substring(with: runs[0].range) == "hi")
    }
}

@Suite struct VoiceChoice {
    @Test func noveltyAndEloquenceVoicesAreNeverOffered() {
        let offered = Set(Voices.options().map(\.id))
        for v in AVSpeechSynthesisVoice.speechVoices() {
            if v.voiceTraits.contains(.isNoveltyVoice) || v.identifier.contains(".eloquence.") {
                #expect(!offered.contains(v.identifier), "\(v.name) should not be offered")
            }
        }
    }

    @Test func optionsAreSortedBestTierFirst() {
        let tiers = Voices.options().map(\.tier.rawValue)
        #expect(tiers == tiers.sorted(by: >))
    }

    @Test func autoSkipsPersonalVoices() {
        let opts = [
            VoiceOption(id: "p", name: "Lily's Voice", language: "en-US", tier: .personal),
            VoiceOption(id: "s", name: "Samantha", language: "en-US", tier: .standard),
        ]
        #expect(Voices.best(in: opts)?.id == "s")
        #expect(Voices.best(in: [opts[0]])?.id == "p")   // only a personal voice: use it
    }

    @Test func autoPrefersPremium() {
        let opts = [
            VoiceOption(id: "a", name: "Ava", language: "en-US", tier: .premium),
            VoiceOption(id: "s", name: "Samantha", language: "en-US", tier: .standard),
        ]
        #expect(Voices.best(in: opts)?.id == "a")
    }

    @Test func unknownVoiceFallsBackToAuto() {
        #expect(Voices.resolve("com.example.missing-voice")?.identifier == Voices.resolve(Voices.autoID)?.identifier)
    }
}

@Suite struct SentenceNavigation {
    let text = "First sentence here. Second one follows. Third ends it." as NSString

    @Test func findsSentenceStarts() {
        let starts = ReaderPanel.sentenceStarts(in: text)
        #expect(starts.map { text.substring(from: $0).prefix(5) } == ["First", "Secon", "Third"])
    }

    @Test func backFromMidSentenceGoesToItsStart() {
        let starts = ReaderPanel.sentenceStarts(in: text)
        let mid = text.range(of: "follows").location
        #expect(ReaderPanel.previousSentence(from: mid, starts: starts) == starts[1])
    }

    @Test func backFromFirstWordGoesToThePreviousSentence() {
        let starts = ReaderPanel.sentenceStarts(in: text)
        #expect(ReaderPanel.previousSentence(from: starts[2], starts: starts) == starts[1])
        #expect(ReaderPanel.previousSentence(from: 0, starts: starts) == 0)
    }

    @Test func forwardGoesToTheNextSentenceOrNowhere() {
        let starts = ReaderPanel.sentenceStarts(in: text)
        #expect(ReaderPanel.nextSentence(from: 3, starts: starts) == starts[1])
        #expect(ReaderPanel.nextSentence(from: starts[2], starts: starts) == nil)
    }
}

@Suite struct SpeedLabels {
    @Test func dropsTrailingZero() {
        #expect(SpeakSettings.label(forRate: 1.0) == "1\u{00D7}")
        #expect(SpeakSettings.label(forRate: 1.25) == "1.25\u{00D7}")
    }
}
