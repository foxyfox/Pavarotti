import BiscottiTestSupport
import Foundation
import Testing
@testable import AppCore

/// Pavarotti: Join & Record keeps one recording running while the user is
/// still joining (Meet lobby, Google account switch in Safari).
@Suite("AppCore -- Join & Record join phase")
struct JoinPhaseTests {
    private static let safariMic = [makeAudioProcess(bundleID: "com.apple.Safari", input: true, output: true)]
    private static let safariQuiet = [makeAudioProcess(bundleID: "com.apple.Safari", input: false, output: true)]

    @MainActor
    private func makeJoiningFixture(_ name: String) async throws -> (CoreFixture, FakeScheduler) {
        let fix = try makeCoreFixture(useFakeScheduler: true, useImmediateDetectorClock: true, testName: name)
        let scheduler = try #require(fix.fakeScheduler)
        try await fix.store.updateSettings { $0.onboardingComplete = true }
        await fix.core.onLaunch()
        await fix.core.startJoiningRecording(eventKey: nil)
        return (fix, scheduler)
    }

    @Test("mic going quiet while joining does not start the countdown")
    @MainActor
    func quietMicWhileJoiningKeepsRecording() async throws {
        let (fix, scheduler) = try await makeJoiningFixture("JoinPhaseQuiet")
        defer { fix.cleanup() }
        guard case .recording = fix.core.runState else {
            Issue.record("Expected recording"); return
        }

        // Private Google account: Safari takes the mic, then reloads for the switch.
        fix.fakeActivitySource.emit(Self.safariMic)
        try await Task.sleep(for: .milliseconds(200))
        fix.fakeActivitySource.emit(Self.safariQuiet)
        try await Task.sleep(for: .milliseconds(300))

        #expect(fix.core.autoStop == nil)
        scheduler.advance(by: .seconds(20))
        try await Task.sleep(for: .milliseconds(100))
        #expect(fix.core.recording.state.isRecording == true)
        _ = await fix.core.stopRecording()
    }

    @Test("join phase ending with the mic still quiet starts the normal countdown")
    @MainActor
    func joinPhaseEndArmsCountdown() async throws {
        let (fix, scheduler) = try await makeJoiningFixture("JoinPhaseEnd")
        defer { fix.cleanup() }
        guard case .recording = fix.core.runState else {
            Issue.record("Expected recording"); return
        }

        fix.fakeActivitySource.emit(Self.safariMic)
        try await Task.sleep(for: .milliseconds(200))
        fix.fakeActivitySource.emit(Self.safariQuiet)
        try await Task.sleep(for: .milliseconds(300))
        #expect(fix.core.autoStop == nil)

        scheduler.advance(by: AutoStopGuard.joinPhase)
        try await pollUntil { fix.core.autoStop != nil }
        #expect(fix.core.autoStop?.total == 10)

        scheduler.advance(by: .seconds(10))
        try await pollUntil { fix.core.runState == .idle }
        #expect(fix.core.recording.state.isRecording == false)
    }

    @Test("mic back before the join phase ends: no countdown, recording goes on")
    @MainActor
    func micBackDuringJoinPhaseKeepsRecording() async throws {
        let (fix, scheduler) = try await makeJoiningFixture("JoinPhaseBack")
        defer { fix.cleanup() }
        guard case .recording = fix.core.runState else {
            Issue.record("Expected recording"); return
        }

        fix.fakeActivitySource.emit(Self.safariMic)
        try await Task.sleep(for: .milliseconds(200))
        fix.fakeActivitySource.emit(Self.safariQuiet)
        try await Task.sleep(for: .milliseconds(300))
        // Business account: Safari takes the mic again and the call runs.
        fix.fakeActivitySource.emit(Self.safariMic)
        try await Task.sleep(for: .milliseconds(200))

        scheduler.advance(by: AutoStopGuard.joinPhase)
        try await Task.sleep(for: .milliseconds(300))
        #expect(fix.core.autoStop == nil)
        #expect(fix.core.recording.state.isRecording == true)

        // The real end of the call still stops the recording as usual.
        fix.fakeActivitySource.emit(Self.safariQuiet)
        try await pollUntil { fix.core.autoStop != nil }
        _ = await fix.core.stopRecording()
    }

    @Test("in the call for 30 s ends the join phase, so hanging up stops as usual")
    @MainActor
    func settledCallEndStartsCountdown() async throws {
        let (fix, scheduler) = try await makeJoiningFixture("JoinPhaseSettled")
        defer { fix.cleanup() }
        guard case let .recording(meetingID) = fix.core.runState else {
            Issue.record("Expected recording"); return
        }

        // Private account preview, account switch, business account call.
        fix.fakeActivitySource.emit(Self.safariMic)
        try await Task.sleep(for: .milliseconds(200))
        fix.fakeActivitySource.emit(Self.safariQuiet)
        try await Task.sleep(for: .milliseconds(300))
        fix.fakeActivitySource.emit(Self.safariMic)
        try await Task.sleep(for: .milliseconds(300))
        #expect(fix.core.autoStopGuard.isJoining(meetingID))

        scheduler.advance(by: AutoStopGuard.settle)
        try await pollUntil { !fix.core.autoStopGuard.isJoining(meetingID) }
        #expect(fix.core.autoStop == nil)

        // Hanging up a minute into the call stops the recording.
        fix.fakeActivitySource.emit(Self.safariQuiet)
        try await pollUntil { fix.core.autoStop != nil }
        scheduler.advance(by: .seconds(10))
        try await pollUntil { fix.core.runState == .idle }
        #expect(fix.core.recording.state.isRecording == false)
    }

    @Test("the mic going quiet before 30 s keeps the join phase")
    @MainActor
    func shortPreviewKeepsJoinPhase() async throws {
        let (fix, scheduler) = try await makeJoiningFixture("JoinPhaseShortPreview")
        defer { fix.cleanup() }
        guard case let .recording(meetingID) = fix.core.runState else {
            Issue.record("Expected recording"); return
        }

        fix.fakeActivitySource.emit(Self.safariMic)
        try await Task.sleep(for: .milliseconds(200))
        fix.fakeActivitySource.emit(Self.safariQuiet)
        try await Task.sleep(for: .milliseconds(300))

        scheduler.advance(by: AutoStopGuard.settle)
        try await Task.sleep(for: .milliseconds(200))
        #expect(fix.core.autoStopGuard.isJoining(meetingID))
        #expect(fix.core.autoStop == nil)
        _ = await fix.core.stopRecording()
    }

    @Test("a stop ends the join phase")
    @MainActor
    func stopEndsJoinPhase() async throws {
        let (fix, _) = try await makeJoiningFixture("JoinPhaseStop")
        defer { fix.cleanup() }
        guard case let .recording(meetingID) = fix.core.runState else {
            Issue.record("Expected recording"); return
        }
        #expect(fix.core.autoStopGuard.isJoining(meetingID))
        _ = await fix.core.stopRecording()
        #expect(fix.core.autoStopGuard.joiningMeetingID == nil)
    }

    @Test("a plain recording has no join phase")
    @MainActor
    func plainRecordingHasNoJoinPhase() async throws {
        let fix = try makeCoreFixture(useFakeScheduler: true, testName: "JoinPhasePlain")
        defer { fix.cleanup() }
        try await fix.store.updateSettings { $0.onboardingComplete = true }
        await fix.core.onLaunch()
        await fix.core.startRecording()
        #expect(fix.core.autoStopGuard.joiningMeetingID == nil)
        _ = await fix.core.stopRecording()
    }
}
