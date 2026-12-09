import DataStore
import Foundation
import Testing
@testable import Intelligence

/// Pavarotti: imported voices go along when two people are merged.
@Suite("Person merge: voices")
struct PersonMergeVoicesTests {
    @Test("Imported voices of the source belong to the target afterwards")
    func importedVoicesFollow() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "merge-voices-\(UUID().uuidString)")
        let store = ImportedVoiceStore(fileURL: folder.appending(path: "imported-voices.json"))
        let source = UUID(), target = UUID()
        let date = Date(timeIntervalSince1970: 1_760_000_000)
        let voice = ImportedVoice(
            id: UUID(), personID: source, name: "Max", vector: [1, 0], model: "m",
            samples: 2, speechSeconds: 30, updatedAt: date
        )
        let own = ImportedVoice(
            id: UUID(), personID: nil, name: "You", vector: [0, 1], model: "m",
            samples: 3, speechSeconds: 40, updatedAt: date
        )
        try store.save([voice, own])

        try store.follow(PersonMerge(sourceID: source, targetID: target))

        let loaded = store.load()
        #expect(loaded.map(\.personID) == [target, nil])
        #expect(loaded.first?.vector == [1, 0])
    }
}
