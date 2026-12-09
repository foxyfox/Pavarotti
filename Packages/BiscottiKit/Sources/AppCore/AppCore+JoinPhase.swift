import Foundation

/// Pavarotti: what keeps a recording from stopping by itself too early.
///
/// Join & Record starts the recording before the user is in the call. Joining
/// Google Meet in Safari can release the mic for a while (lobby, switching from
/// a private to a business Google account reloads the page and asks for the
/// camera and mic again). Upstream's auto-stop then stopped the recording 15 s
/// after the mic went quiet, even when Safari took the mic again. The join
/// phase defers that countdown, and `.micUsersResumed` cancels a running one.
/// The phase ends early once a meeting app has held the mic for `settle`: the
/// user is then in the call, and hanging up stops the recording as usual.
struct AutoStopGuard {
    /// How long after Join & Record the mic going quiet never stops the recording.
    static let joinPhase: Duration = .seconds(300)

    /// How long the mic must stay in use for the user to count as in the call.
    /// A Meet preview in the wrong Google account is usually left sooner.
    static let settle: Duration = .seconds(30)

    /// The auto-stop countdown. Cancelled on Keep Recording, a manual stop, or
    /// when another app uses the mic again.
    var countdownTask: Task<Void, Never>?

    /// The recording that is still in its join phase, if any.
    var joiningMeetingID: UUID?

    /// Ends the join phase after `joinPhase`.
    var joinPhaseTask: Task<Void, Never>?

    /// Ends the join phase once the mic stayed in use for `settle`.
    var settleTask: Task<Void, Never>?

    /// Every other app released the mic and none has taken it again since.
    var micUsersAbsent = false

    func isJoining(_ meetingID: UUID) -> Bool {
        joiningMeetingID == meetingID
    }

    mutating func endJoinPhase() {
        joinPhaseTask?.cancel()
        joinPhaseTask = nil
        cancelSettling()
        joiningMeetingID = nil
    }

    mutating func cancelSettling() {
        settleTask?.cancel()
        settleTask = nil
    }
}
