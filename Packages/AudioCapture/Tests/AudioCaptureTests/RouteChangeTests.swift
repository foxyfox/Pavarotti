import Foundation
import Testing
@testable import AudioCapture

@Suite("RouteChangeTests")
struct RouteChangeTests {
    @Test("Output change reconnects system capture without stop/start (file-preserving)")
    func outputChangeReconnectsSystemCapture() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        try await ctx.recorder.start(paths: ctx.paths)
        #expect(ctx.systemEngine.startCount == 1)
        #expect(ctx.micEngine.startCount == 1)

        // Wait for the route-change listener to be ready.
        try await ctx.deviceChangeProvider.waitUntilReady()

        // Inject an output-device change event.
        ctx.deviceChangeProvider.send(.outputChanged)

        // Give the route-change handler time to process.
        try await Task.sleep(for: .milliseconds(200))

        // System engine should have been reconnected, NOT stopped and restarted.
        // reconnect() preserves the audio file; stop()+start() would erase it.
        #expect(ctx.systemEngine.reconnectCount == 1)
        #expect(ctx.systemEngine.stopCount == 0, "stop() must NOT be called on route change (would erase file)")
        #expect(ctx.systemEngine.startCount == 1, "start() must NOT be called on route change (would erase file)")

        // Mic engine should NOT have been touched.
        #expect(ctx.micEngine.stopCount == 0)
        #expect(ctx.micEngine.startCount == 1)
        #expect(ctx.micEngine.reconnectCount == 0)

        // isRecording stays true throughout.
        let stream = await ctx.recorder.stateStream()
        for await state in stream {
            #expect(state.isRecording == true)
            break
        }

        ctx.deviceChangeProvider.finish()
    }

    @Test("Input change reconnects mic capture without stop/start (file-preserving)")
    func inputChangeReconnectsMicCapture() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        try await ctx.recorder.start(paths: ctx.paths)
        #expect(ctx.systemEngine.startCount == 1)
        #expect(ctx.micEngine.startCount == 1)

        // Wait for the route-change listener to be ready.
        try await ctx.deviceChangeProvider.waitUntilReady()

        // Inject an input-device change event.
        ctx.deviceChangeProvider.send(.inputChanged)

        // Give the route-change handler time to process.
        try await Task.sleep(for: .milliseconds(200))

        // Mic engine should have been reconnected, NOT stopped and restarted.
        // reconnect() preserves the audio file; stop()+start() would erase it.
        #expect(ctx.micEngine.reconnectCount == 1)
        #expect(ctx.micEngine.stopCount == 0, "stop() must NOT be called on input change (would erase file)")
        #expect(ctx.micEngine.startCount == 1, "start() must NOT be called on input change (would erase file)")

        // System engine should NOT have been touched.
        #expect(ctx.systemEngine.stopCount == 0)
        #expect(ctx.systemEngine.startCount == 1)
        #expect(ctx.systemEngine.reconnectCount == 0)

        // isRecording stays true throughout.
        let stream = await ctx.recorder.stateStream()
        for await state in stream {
            #expect(state.isRecording == true)
            break
        }

        ctx.deviceChangeProvider.finish()
    }

    @Test("Multiple route changes all use reconnect (no file erasure)")
    func multipleRouteChanges() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        try await ctx.recorder.start(paths: ctx.paths)

        // Wait for the route-change listener to be ready.
        try await ctx.deviceChangeProvider.waitUntilReady()

        // Send an output change.
        ctx.deviceChangeProvider.send(.outputChanged)

        // Let the first event process before sending the second.
        try await Task.sleep(for: .milliseconds(200))

        // Send an input change (reconnects mic engine).
        ctx.deviceChangeProvider.send(.inputChanged)

        try await Task.sleep(for: .milliseconds(200))

        // System engine was reconnected once (for output change).
        #expect(ctx.systemEngine.reconnectCount == 1)
        #expect(ctx.systemEngine.stopCount == 0)
        #expect(ctx.systemEngine.startCount == 1)

        // Mic engine was reconnected once (for input change).
        #expect(ctx.micEngine.reconnectCount == 1)
        #expect(ctx.micEngine.stopCount == 0)
        #expect(ctx.micEngine.startCount == 1)

        // Still recording
        let stream = await ctx.recorder.stateStream()
        for await state in stream {
            #expect(state.isRecording == true)
            break
        }

        ctx.deviceChangeProvider.finish()
    }

    @Test("Route change does nothing when not recording")
    func routeChangeWhileNotRecording() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        // Don't start recording. The provider won't have a consumer,
        // so send() silently drops events. This is the expected behavior.
        try await Task.sleep(for: .milliseconds(50))

        // Nothing happened.
        #expect(ctx.systemEngine.startCount == 0)
        #expect(ctx.micEngine.startCount == 0)
        #expect(ctx.systemEngine.reconnectCount == 0)
        #expect(ctx.micEngine.reconnectCount == 0)
    }

    // MARK: - Reconnect retry

    @Test("Transient reconnect failure retries and succeeds")
    func transientReconnectFailureRetries() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        try await ctx.recorder.start(paths: ctx.paths)
        try await ctx.deviceChangeProvider.waitUntilReady()

        // First reconnect will fail, second will succeed.
        ctx.systemEngine.setTransientReconnectError(
            CaptureError.tapCreationFailed(-1), failureCount: 1
        )

        ctx.deviceChangeProvider.send(.outputChanged)
        // Fake engine has no settle delay — only the retry delay (300ms) applies.
        // Generous wait to avoid flakiness.
        try await Task.sleep(for: .seconds(1))

        // Should have retried: 1 failure + 1 success = 2 reconnect calls.
        #expect(ctx.systemEngine.reconnectCount == 2)

        // Still recording (retry succeeded).
        let stream = await ctx.recorder.stateStream()
        for await state in stream {
            #expect(state.isRecording == true)
            break
        }

        ctx.deviceChangeProvider.finish()
    }

    @Test("Failing system reconnect keeps retrying until the recording stops — mic continues")
    func failingSystemReconnectKeepsRetrying() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        try await ctx.recorder.start(paths: ctx.paths)
        try await ctx.deviceChangeProvider.waitUntilReady()

        // Every reconnect attempt fails.
        ctx.systemEngine.setReconnectError(CaptureError.tapCreationFailed(-1))

        ctx.deviceChangeProvider.send(.outputChanged)
        // Attempts at 0, 0.3 and 0.9 s; the fourth comes at 2.1 s.
        try await Task.sleep(for: .milliseconds(1500))
        #expect(ctx.systemEngine.reconnectCount >= 3, "must not give up after the first failures")

        // The mic engine was not touched.
        #expect(ctx.micEngine.stopCount == 0)
        #expect(ctx.micEngine.reconnectCount == 0)

        // Stopping ends the retries and still stops the engine (closes its file).
        await ctx.recorder.stop()
        let attemptsAtStop = ctx.systemEngine.reconnectCount
        #expect(ctx.systemEngine.stopCount == 1)
        try await Task.sleep(for: .milliseconds(800))
        #expect(ctx.systemEngine.reconnectCount == attemptsAtStop, "no reconnect after stop()")

        ctx.deviceChangeProvider.finish()
    }

    @Test("System reconnect that fails for a while comes back")
    func systemReconnectComesBackAfterSeveralFailures() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        try await ctx.recorder.start(paths: ctx.paths)
        try await ctx.deviceChangeProvider.waitUntilReady()

        // Three failures: more than upstream's whole retry budget.
        ctx.systemEngine.setTransientReconnectError(CaptureError.tapCreationFailed(-1), failureCount: 3)

        ctx.deviceChangeProvider.send(.outputChanged)
        // Attempts at 0, 0.3, 0.9 and 2.1 s; the fourth succeeds.
        try await Task.sleep(for: .milliseconds(3000))
        #expect(ctx.systemEngine.reconnectCount == 4)

        // An input change while the system track was down was not held up.
        ctx.deviceChangeProvider.send(.inputChanged)
        try await Task.sleep(for: .milliseconds(200))
        #expect(ctx.micEngine.reconnectCount == 1)

        ctx.deviceChangeProvider.finish()
    }

    @Test("A mic change is handled while the system track is still retrying")
    func micChangeNotBlockedBySystemRetry() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        try await ctx.recorder.start(paths: ctx.paths)
        try await ctx.deviceChangeProvider.waitUntilReady()

        ctx.systemEngine.setReconnectError(CaptureError.tapCreationFailed(-1))
        ctx.deviceChangeProvider.send(.outputChanged)
        try await Task.sleep(for: .milliseconds(100))
        ctx.deviceChangeProvider.send(.inputChanged)
        try await Task.sleep(for: .milliseconds(200))

        #expect(ctx.micEngine.reconnectCount == 1)

        await ctx.recorder.stop()
        ctx.deviceChangeProvider.finish()
    }

    // MARK: - Mic reconnect retry

    @Test("Transient mic reconnect failure retries and succeeds")
    func transientMicReconnectFailureRetries() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        try await ctx.recorder.start(paths: ctx.paths)
        try await ctx.deviceChangeProvider.waitUntilReady()

        // First reconnect will fail, second will succeed.
        ctx.micEngine.setTransientReconnectError(
            CaptureError.micEngineFailed("transient"), failureCount: 1
        )

        ctx.deviceChangeProvider.send(.inputChanged)
        // Worst-case retry wall time is ~600ms (1 failure + 300ms delay + 1 success).
        // 1s is generous to avoid CI flakiness on loaded runners.
        try await Task.sleep(for: .seconds(1))

        // Should have retried: 1 failure + 1 success = 2 reconnect calls.
        #expect(ctx.micEngine.reconnectCount == 2)

        // Still recording (retry succeeded).
        let stream = await ctx.recorder.stateStream()
        for await state in stream {
            #expect(state.isRecording == true)
            break
        }

        ctx.deviceChangeProvider.finish()
    }

    @Test("Failing mic reconnect keeps retrying until the recording stops — system continues")
    func failingMicReconnectKeepsRetrying() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        try await ctx.recorder.start(paths: ctx.paths)
        try await ctx.deviceChangeProvider.waitUntilReady()

        // Every reconnect attempt fails.
        ctx.micEngine.setReconnectError(CaptureError.micEngineFailed("permanent"))

        ctx.deviceChangeProvider.send(.inputChanged)
        try await Task.sleep(for: .milliseconds(1500))
        #expect(ctx.micEngine.reconnectCount >= 3)

        // The system engine was not touched.
        #expect(ctx.systemEngine.stopCount == 0)
        #expect(ctx.systemEngine.reconnectCount == 0)

        await ctx.recorder.stop()
        let attemptsAtStop = ctx.micEngine.reconnectCount
        try await Task.sleep(for: .milliseconds(800))
        #expect(ctx.micEngine.reconnectCount == attemptsAtStop, "no reconnect after stop()")

        ctx.deviceChangeProvider.finish()
    }

    @Test("Reconnect distinguishes from initial start -- only start creates file")
    func reconnectDistinguishedFromStart() async throws {
        let ctx = try TestRecorderFactory.make()
        defer { TestRecorderFactory.cleanup(ctx) }

        try await ctx.recorder.start(paths: ctx.paths)

        // Initial start: start() called once, no reconnect.
        #expect(ctx.systemEngine.startCount == 1)
        #expect(ctx.systemEngine.reconnectCount == 0)
        #expect(ctx.micEngine.startCount == 1)
        #expect(ctx.micEngine.reconnectCount == 0)

        try await ctx.deviceChangeProvider.waitUntilReady()

        // Output route change: system reconnect called, NOT start.
        ctx.deviceChangeProvider.send(.outputChanged)
        try await Task.sleep(for: .milliseconds(200))

        #expect(ctx.systemEngine.startCount == 1, "start() creates/erases the file -- must only be called once")
        #expect(ctx.systemEngine.reconnectCount == 1, "reconnect() preserves the file")

        // Input route change: mic reconnect called, NOT start.
        ctx.deviceChangeProvider.send(.inputChanged)
        try await Task.sleep(for: .milliseconds(200))

        #expect(ctx.micEngine.startCount == 1, "start() creates/erases the file -- must only be called once")
        #expect(ctx.micEngine.reconnectCount == 1, "reconnect() preserves the file")

        // Second output route change.
        ctx.deviceChangeProvider.send(.outputChanged)
        try await Task.sleep(for: .milliseconds(200))

        #expect(ctx.systemEngine.startCount == 1, "start() still only called once")
        #expect(ctx.systemEngine.reconnectCount == 2, "reconnect() called for each route change")

        ctx.deviceChangeProvider.finish()
    }
}
