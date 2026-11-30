import AVFoundation
import Foundation
import Testing
@testable import ReadrSpeak

@Suite struct SpeedList {
    @Test func keepsTheOldSpeedsAndGoesUpToThreeTimes() {
        #expect(Array(SpeakSettings.speeds.prefix(6)) == [0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
        #expect(SpeakSettings.speeds.suffix(2) == [2.5, 3.0])
        #expect(SpeakSettings.speeds == SpeakSettings.speeds.sorted())
    }

    @Test func labelsDropTrailingZero() {
        #expect(SpeakSettings.label(forRate: 3.0) == "3\u{00D7}")
        #expect(SpeakSettings.label(forRate: 2.5) == "2.5\u{00D7}")
    }

    @Test func appleRateRisesWithSpeedAndStaysInRange() {
        let rates = SpeakSettings.speeds.map { SpeakSettings.appleRate(forSpeed: $0) }
        #expect(rates == rates.sorted())
        #expect(Set(rates).count == rates.count)     // every speed is distinct
        #expect(rates.allSatisfy { $0 >= AVSpeechUtteranceMinimumSpeechRate && $0 <= AVSpeechUtteranceMaximumSpeechRate })
        #expect(SpeakSettings.appleRate(forSpeed: 1.0) == AVSpeechUtteranceDefaultSpeechRate)
        #expect(SpeakSettings.appleRate(forSpeed: 3.0) == AVSpeechUtteranceMaximumSpeechRate)
        #expect(SpeakSettings.appleRate(forSpeed: 9.0) == AVSpeechUtteranceMaximumSpeechRate)
    }
}

@Suite struct SleepTimerLogic {
    @Test func offersTheListedChoices() {
        #expect(SleepTimer.allCases == [.off, .minutes(5), .minutes(15), .minutes(30), .endOfRead])
        #expect(SleepTimer.allCases.map(\.label) == ["Off", "5 minutes", "15 minutes", "30 minutes", "End of this read"])
    }

    @Test func deadlinesOnlyForTimedChoices() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(SleepTimer.off.deadline(from: now) == nil)
        #expect(SleepTimer.endOfRead.deadline(from: now) == nil)
        #expect(SleepTimer.minutes(15).deadline(from: now) == now.addingTimeInterval(900))
        #expect(SleepTimer.minutes(0).deadline(from: now) == nil)
    }

    @Test func expiresAtTheDeadlineNotBefore() {
        let now = Date(timeIntervalSince1970: 1_000)
        let deadline = SleepTimer.minutes(5).deadline(from: now)
        #expect(!SleepTimer.isExpired(deadline: deadline, now: now.addingTimeInterval(299)))
        #expect(SleepTimer.isExpired(deadline: deadline, now: now.addingTimeInterval(300)))
        #expect(!SleepTimer.isExpired(deadline: nil, now: now.addingTimeInterval(1_000_000)))
    }

    @Test func remainingNeverGoesNegative() {
        let now = Date(timeIntervalSince1970: 1_000)
        let deadline = now.addingTimeInterval(90)
        #expect(SleepTimer.remaining(deadline: deadline, now: now) == 90)
        #expect(SleepTimer.remaining(deadline: deadline, now: now.addingTimeInterval(500)) == 0)
        #expect(SleepTimer.remaining(deadline: nil, now: now) == nil)
        #expect(SleepTimer.remainingLabel(90) == "2 min left")
        #expect(SleepTimer.remainingLabel(30) == "30 s left")
    }

    @Test func onlyEndOfReadClosesWhenTheReadEnds() {
        #expect(SleepTimer.endOfRead.closesWhenReadEnds)
        #expect(!SleepTimer.minutes(5).closesWhenReadEnds)
        #expect(!SleepTimer.off.closesWhenReadEnds)
    }
}

@MainActor @Suite(.serialized) struct AudioExportFiles {
    private func export(to name: String) async throws -> (Error?, Int) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("readr-\(UUID().uuidString)-\(name)")
        defer { try? FileManager.default.removeItem(at: url) }
        let exporter = AudioExporter()
        var finished = false
        var failure: Error?
        exporter.export("Readr saves this sentence as a short audio file.", to: url) { e in failure = e; finished = true }
        for _ in 0..<300 where !finished { try await Task.sleep(nanoseconds: 100_000_000) }
        #expect(finished, "the export never finished")
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (failure, (attrs?[.size] as? Int) ?? 0)
    }

    @Test func writesACafFile() async throws {
        let (error, size) = try await export(to: "a.caf")
        #expect(error == nil)
        #expect(size > 1_000)
    }

    @Test func writesAnM4aFile() async throws {
        let (error, size) = try await export(to: "a.m4a")
        #expect(error == nil)
        #expect(size > 1_000)
    }
}

@Suite struct AudioFormats {
    @Test func fileExtensionPicksTheFormat() {
        #expect(AudioExporter.Format.forURL(URL(fileURLWithPath: "/tmp/a.caf")) == .caf)
        #expect(AudioExporter.Format.forURL(URL(fileURLWithPath: "/tmp/a.CAF")) == .caf)
        #expect(AudioExporter.Format.forURL(URL(fileURLWithPath: "/tmp/a.m4a")) == .m4a)
        #expect(AudioExporter.Format.forURL(URL(fileURLWithPath: "/tmp/a")) == .m4a)
    }
}
