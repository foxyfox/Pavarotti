import DataStore
import Foundation
import Testing
@testable import Intelligence

/// Pavarotti: only speakers a human named, with enough speech, teach voices.
@Suite("Voice training")
struct VoiceTrainingTests {
    private static func entry(_ speakerID: Int, person: UUID?, userSet: Bool = true, seconds: Double = 30) -> VoiceprintData {
        VoiceprintData(
            meetingID: UUID(), meetingTitle: "Sync", meetingDate: Date(timeIntervalSince1970: 1_760_000_000),
            transcriptID: UUID(), speakerID: speakerID, vector: [0.1, 0.2], speakingDuration: seconds,
            tag: person.map { SpeakerTagData(personID: $0, userSet: userSet) }
        )
    }

    @Test("AI names are dropped, the voice stays unnamed")
    func aiNamesDropped() {
        let laura = UUID(), petra = UUID()
        let corpus = VoiceprintCorpusData(
            kind: .raw, space: "space",
            entries: [Self.entry(0, person: laura), Self.entry(1, person: petra, userSet: false), Self.entry(2, person: nil)],
            people: [
                laura: PersonData(id: laura, name: "Laura", email: nil),
                petra: PersonData(id: petra, name: "Petra", email: nil)
            ]
        )

        let trained = VoiceTraining.corpus(corpus)

        #expect(trained.entries.map(\.tag?.personID) == [laura, nil, nil])
        #expect(trained.entries.map(\.speakerID) == [0, 1, 2])
        #expect(Set(trained.people.keys) == [laura])
    }

    @Test("Speakers with less than 15 seconds of speech teach nothing")
    func shortSpeakersDropped() {
        let laura = UUID()
        let corpus = VoiceprintCorpusData(
            kind: .raw, space: "space",
            entries: [Self.entry(0, person: laura, seconds: 4), Self.entry(1, person: laura, seconds: 15), Self.entry(2, person: nil, seconds: 3)],
            people: [laura: PersonData(id: laura, name: "Laura", email: nil)]
        )

        let trained = VoiceTraining.corpus(corpus)

        #expect(trained.entries.map(\.speakerID) == [1])
    }
}
