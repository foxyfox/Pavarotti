import Foundation
import Testing
import Transcription
@testable import DataStore

/// Pavarotti: the people page lists everyone with the meetings that name them.
@Suite("People overview")
struct PeopleOverviewTests {
    @Test("Named speakers are grouped by person, with who named them and their speech")
    func overview() async throws {
        let store = try DataStore(storage: .inMemory)
        let laura = try await store.findOrCreatePerson(name: "Laura", email: nil)
        let tom = try await store.findOrCreatePerson(name: "Tom", email: nil)
        let meetingID = try await store.createMeeting(title: "Weekly")
        let segments = (0 ..< 3).map { speakerID in
            TranscriptSegment(
                speakerID: speakerID, speakerLabel: "Speaker \(speakerID)", startTime: 0, endTime: 30,
                text: "Hallo", confidence: 0.9, noSpeechProbability: 0.1, words: nil
            )
        }
        let result = TranscriptResult(
            transcriptionMethodId: "v1", language: "de", speakerCount: 3, segments: segments, processingDuration: 1
        )
        let transcriptID = try await store.addTranscript(result, vocabularyUsed: [], mappedEventIdentifier: nil, to: meetingID)
        try await store.setPreferredTranscript(transcriptID, for: meetingID)
        try await store.addVoiceprints(
            [NewVoiceprint(speakerID: 0, vector: [1, 0], speakingDuration: 40),
             NewVoiceprint(speakerID: 1, vector: [0, 1], speakingDuration: 5),
             NewVoiceprint(speakerID: 2, vector: [1, 1], speakingDuration: 20)],
            kind: .raw, space: "space", to: transcriptID
        )
        try await store.setSpeakerAssignment(speakerID: 0, personID: laura, for: transcriptID)
        try await store.setSpeakerAssignments([1: laura, 2: tom], for: transcriptID)

        let people = try await store.peopleOverview()

        #expect(people.map(\.person.name) == ["Laura", "Tom"])
        let lauraSpeaker = try #require(people[0].speakers.first)
        #expect(lauraSpeaker.speakerIDs == [0, 1])
        #expect(lauraSpeaker.seconds == 45)
        #expect(lauraSpeaker.userSet)
        #expect(people[1].speakers.first?.userSet == false)
    }
}
