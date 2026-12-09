import DataStore
import Foundation

/// Pavarotti: which earlier speakers teach a person's voice. Every person counts (there is
/// no consent step), but only speakers a human named do, and only when they spoke long
/// enough: AI guesses and a few seconds of "Hallo" or "Ciao" made voices drift onto the
/// wrong people.
enum VoiceTraining {
    /// Speakers with less speech than this teach no voice: their embeddings are noise.
    static let minimumSpeechSeconds: Double = 15

    /// The corpus without short speakers, and with only the names a human set.
    static func corpus(_ corpus: VoiceprintCorpusData) -> VoiceprintCorpusData {
        let entries = corpus.entries.compactMap { entry -> VoiceprintData? in
            guard entry.speakingDuration >= minimumSpeechSeconds else { return nil }
            guard let tag = entry.tag, !tag.userSet else { return entry }
            return VoiceprintData(
                meetingID: entry.meetingID, meetingTitle: entry.meetingTitle, meetingDate: entry.meetingDate,
                transcriptID: entry.transcriptID, speakerID: entry.speakerID,
                vector: entry.vector, speakingDuration: entry.speakingDuration, tag: nil
            )
        }
        let named = Set(entries.compactMap(\.tag?.personID))
        return VoiceprintCorpusData(
            kind: corpus.kind, space: corpus.space,
            entries: entries, people: corpus.people.filter { named.contains($0.key) }
        )
    }
}
