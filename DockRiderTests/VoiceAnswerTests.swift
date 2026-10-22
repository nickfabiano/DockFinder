import XCTest
@testable import DockRider

/// The mic only takes a short, clear yes or no, so ducked music or a podcast is unlikely to answer for the rider.
final class VoiceAnswerTests: XCTestCase {
    func testShortClearReplies() {
        XCTAssertEqual(VoiceAnswerParser.parse("Yes please"), .yes)
        XCTAssertEqual(VoiceAnswerParser.parse("Okay."), .yes)
        XCTAssertEqual(VoiceAnswerParser.parse("Switch docks"), .yes)
        XCTAssertEqual(VoiceAnswerParser.parse("Nope"), .no)
        XCTAssertEqual(VoiceAnswerParser.parse("Keep my dock"), .no)
    }

    func testDontSwitchIsANo() {
        XCTAssertEqual(VoiceAnswerParser.parse("Don't switch"), .no)
        XCTAssertEqual(VoiceAnswerParser.parse("Don\u{2019}t switch"), .no) // dictation's curly apostrophe
        XCTAssertEqual(VoiceAnswerParser.parse("do not reroute"), .no)
    }

    func testLongerSpeechIsNotAnAnswer() {
        XCTAssertNil(VoiceAnswerParser.parse("yeah I think we should go"))
        XCTAssertNil(VoiceAnswerParser.parse("no I don't think so"))
    }

    func testMixedRepliesAreAmbiguous() {
        XCTAssertNil(VoiceAnswerParser.parse("yes no"))
        XCTAssertNil(VoiceAnswerParser.parse("okay don't"))
    }
}

final class ReplyDetectorTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func at(_ seconds: TimeInterval) -> Date {
        start.addingTimeInterval(seconds)
    }

    func testShortReplyCountsOnceItStopsChanging() {
        var detector = ReplyDetector()
        detector.heard("Yes", at: at(0))
        XCTAssertNil(detector.answer(at: at(0.5)))
        XCTAssertTrue(detector.isSettling(at: at(0.5)))
        XCTAssertEqual(detector.answer(at: at(0.9)), .yes)
    }

    func testSameTranscriptAgainDoesNotRestartTheWait() {
        var detector = ReplyDetector()
        detector.heard("No", at: at(0))
        detector.heard("No", at: at(0.6))
        XCTAssertEqual(detector.answer(at: at(0.9)), .no)
    }

    func testSpeechThatKeepsGoingNeverAnswers() {
        // A podcast: "Yeah" is followed by more words before it can settle.
        var detector = ReplyDetector()
        detector.heard("Yeah", at: at(0))
        detector.heard("Yeah so", at: at(0.4))
        XCTAssertNil(detector.answer(at: at(1.0)))
        detector.heard("Yeah so anyway the", at: at(0.9))
        XCTAssertNil(detector.answer(at: at(5)))
        XCTAssertFalse(detector.isSettling(at: at(5)))
    }

    func testNothingHeard() {
        let detector = ReplyDetector()
        XCTAssertNil(detector.answer(at: at(10)))
        XCTAssertFalse(detector.isSettling(at: at(10)))
    }
}

final class PromptTapWindowTests: XCTestCase {
    func testFullDockWaitsForATapWhenTheRiderCouldNotAnswerByVoice() {
        // Voice off or no mic: time to tap Keep before rerouting.
        XCTAssertEqual(ReroutePrompt.tapWindow(for: .targetFull, after: .unavailable), 10)
        // The rider heard the question and had the whole listening window: reroute unless they said no.
        XCTAssertEqual(ReroutePrompt.tapWindow(for: .targetFull, after: .noResponse), 0)
    }

    func testCloserDockOfferAlwaysWaitsForATap() {
        XCTAssertEqual(ReroutePrompt.tapWindow(for: .betterDock, after: .noResponse), 20)
        XCTAssertEqual(ReroutePrompt.tapWindow(for: .betterDock, after: .unavailable), 20)
    }
}
