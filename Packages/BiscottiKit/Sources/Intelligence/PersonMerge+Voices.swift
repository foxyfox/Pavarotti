import DataStore
import Foundation

// MARK: - Pavarotti: imported voices follow a merged person

public extension ImportedVoiceStore {
    /// Gives the voices imported for `merge`'s source to its target.
    func follow(_ merge: PersonMerge) throws {
        let voices = load()
        guard voices.contains(where: { $0.personID == merge.sourceID }) else { return }
        try save(voices.map { voice in
            guard voice.personID == merge.sourceID else { return voice }
            return ImportedVoice(
                id: voice.id, personID: merge.targetID, name: voice.name, vector: voice.vector,
                model: voice.model, samples: voice.samples, speechSeconds: voice.speechSeconds,
                updatedAt: voice.updatedAt
            )
        })
    }
}
