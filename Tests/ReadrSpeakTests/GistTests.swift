import Foundation
import Testing
@testable import ReadrSpeak

@Suite struct GistPrompts {
    @Test func shortTextIsKeptWhole() {
        let c = GistPrompt.clip("  A short text.  ")
        #expect(c.text == "A short text.")
        #expect(!c.wasCut)
    }

    @Test func longTextIsCutAtASentenceNearTheLimit() {
        let text = String(repeating: "This is a sentence. ", count: 100)
        let c = GistPrompt.clip(text, limit: 500)
        #expect(c.wasCut)
        #expect(c.text.count <= 500)
        #expect(c.text.hasSuffix("."))
    }

    @Test func promptsCarryTheTextAndTheTask() {
        let p = GistPrompt.summaryPrompt(for: "Cats sleep a lot.")
        #expect(p.contains("Cats sleep a lot."))
        #expect(p.contains("3 bullet points"))
        let q = GistPrompt.quizPrompt(for: "Cats sleep a lot.")
        #expect(q.contains("Cats sleep a lot."))
        #expect(q.contains("3 recall questions"))
        #expect(GistPrompt.quizInstructions.contains("Q: "))
        #expect(GistPrompt.quizInstructions.contains("A: "))
    }

    @Test func promptNeverExceedsTheClip() {
        let huge = String(repeating: "word ", count: 20_000)
        #expect(GistPrompt.summaryPrompt(for: huge).count < GistPrompt.maxCharacters + 200)
    }

    @Test func bulletsLoseTheirMarks() {
        let raw = "- One\n* Two\n\u{2022} Three\n1. Four\n\n"
        #expect(GistPrompt.parseBullets(raw) == ["One", "Two", "Three", "Four"])
        #expect(GistPrompt.parseBullets(raw, limit: 2) == ["One", "Two"])
    }

    @Test func quizPairsAreParsed() {
        let raw = "Q: What do cats do a lot?\nA: Sleep\nQ2: How long?\nA2: Up to 16 hours\nQ3. Why?"
        let qs = GistPrompt.parseQuiz(raw)
        #expect(qs == [
            QuizQuestion(question: "What do cats do a lot?", answer: "Sleep"),
            QuizQuestion(question: "How long?", answer: "Up to 16 hours"),
            QuizQuestion(question: "Why?", answer: ""),
        ])
    }

    @Test func quizIgnoresChatterAndCapsTheCount() {
        let raw = "Here you go:\n" + (1...5).map { "Q: q\($0)\nA: a\($0)" }.joined(separator: "\n")
        let qs = GistPrompt.parseQuiz(raw)
        #expect(qs.count == 3)
        #expect(qs.first?.question == "q1")
        #expect(GistPrompt.parseQuiz("nothing useful").isEmpty)
    }
}
