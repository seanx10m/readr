import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// One recall question and its answer.
struct QuizQuestion: Equatable {
    var question: String
    var answer: String
}

/// Prompt building and reply parsing for Gist. Pure, so it is tested without a model.
enum GistPrompt {
    /// The on-device model has a small context window (about 4,000 tokens). This many
    /// characters of the text fit with room left for the reply.
    static let maxCharacters = 7_000

    static let summaryInstructions = """
        You summarize text for a reader. Reply with exactly 3 short bullet points. \
        Start each bullet with "- ". Use plain words. Use only facts that are in the text.
        """

    static let quizInstructions = """
        You write recall questions about a text, to help the reader check what they remember. \
        Write 3 questions that the text answers. Use only facts that are in the text. \
        Write each as two lines: a line starting with "Q: " and a line starting with "A: " \
        that holds a short answer. Write nothing else.
        """

    /// The text that goes to the model, and whether it had to be cut.
    static func clip(_ text: String, limit: Int = maxCharacters) -> (text: String, wasCut: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return (trimmed, false) }
        var cut = String(trimmed.prefix(limit))
        // End on a sentence or line break when one is near the end, not mid-word.
        if let r = cut.range(of: #"[.!?\n](?=[^.!?\n]*$)"#, options: .regularExpression),
           cut.distance(from: cut.startIndex, to: r.upperBound) > limit * 2 / 3 {
            cut = String(cut[..<r.upperBound])
        }
        return (cut, true)
    }

    static func summaryPrompt(for text: String) -> String {
        "Summarize this text in 3 bullet points.\n\nText:\n\(clip(text).text)"
    }

    static func quizPrompt(for text: String) -> String {
        "Write 3 recall questions with short answers about this text.\n\nText:\n\(clip(text).text)"
    }

    /// Bullets from a reply: one per line, any bullet mark removed. At most `limit`.
    static func parseBullets(_ raw: String, limit: Int = 5) -> [String] {
        let lines = raw.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let bullets = lines.compactMap { line -> String? in
            let stripped = line.replacingOccurrences(of: #"^([-*•]|\d+[.)])\s*"#, with: "", options: .regularExpression)
            return stripped.isEmpty ? nil : stripped
        }
        return Array(bullets.prefix(limit))
    }

    /// Question and answer pairs from a reply that follows `quizInstructions`.
    /// Tolerates "Q1:" numbering and a missing answer. At most `limit`.
    static func parseQuiz(_ raw: String, limit: Int = 3) -> [QuizQuestion] {
        var out: [QuizQuestion] = []
        var pending: String?
        func strip(_ line: String, _ letter: String) -> String? {
            let pattern = "^\\**\(letter)\\d*\\s*[:.)]\\s*\\**\\s*"
            guard line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
            return line.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespaces)
        }
        for raw in raw.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let q = strip(line, "Q") {
                if let p = pending { out.append(QuizQuestion(question: p, answer: "")) }
                pending = q
            } else if let a = strip(line, "A"), let p = pending {
                out.append(QuizQuestion(question: p, answer: a))
                pending = nil
            }
        }
        if let p = pending { out.append(QuizQuestion(question: p, answer: "")) }
        return Array(out.filter { !$0.question.isEmpty }.prefix(limit))
    }
}

enum GistError: LocalizedError {
    case unavailable
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .unavailable: "The on-device model is not available."
        case let .failed(m): m
        }
    }
}

/// Gist: a short on-device summary and recall questions, from Apple's Foundation Models.
/// Nothing leaves the Mac. Needs macOS 26 and Apple Intelligence; elsewhere it reports
/// itself unavailable and the panel hides its button.
enum Gist {
    /// The model can be used right now (macOS 26 or later, Apple Intelligence on, model ready).
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            return SystemLanguageModel.default.availability == .available
        }
        #endif
        return false
    }

    static func summarize(_ text: String) async throws -> [String] {
        let reply = try await respond(instructions: GistPrompt.summaryInstructions,
                                      prompt: GistPrompt.summaryPrompt(for: text))
        let bullets = GistPrompt.parseBullets(reply)
        guard !bullets.isEmpty else { throw GistError.failed("The model gave no summary.") }
        return bullets
    }

    static func quiz(_ text: String) async throws -> [QuizQuestion] {
        let reply = try await respond(instructions: GistPrompt.quizInstructions,
                                      prompt: GistPrompt.quizPrompt(for: text))
        let questions = GistPrompt.parseQuiz(reply)
        guard !questions.isEmpty else { throw GistError.failed("The model gave no questions.") }
        return questions
    }

    private static func respond(instructions: String, prompt: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            guard SystemLanguageModel.default.availability == .available else { throw GistError.unavailable }
            do {
                let session = LanguageModelSession(instructions: instructions)
                return try await session.respond(to: prompt).content
            } catch {
                throw GistError.failed(error.localizedDescription)
            }
        }
        #endif
        throw GistError.unavailable
    }
}
