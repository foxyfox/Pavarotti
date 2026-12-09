import DataStore
import Foundation
import Testing
@testable import Intelligence

/// Pavarotti: entries that are probably one human are suggested for merging.
@Suite("People duplicates")
struct PeopleDuplicatesTests {
    private static func person(_ name: String, email: String? = nil, meetings: Int = 0) -> PersonOverviewData {
        let speakers = (0 ..< meetings).map { index in
            PersonSpeakerData(
                meetingID: UUID(), meetingTitle: "Sync", meetingDate: Date(timeIntervalSince1970: Double(index)),
                transcriptID: UUID(), speakerIDs: [0], seconds: 60, userSet: true
            )
        }
        return PersonOverviewData(person: PersonData(id: UUID(), name: name, email: email), speakers: speakers)
    }

    @Test("A first name alone and the full name are suggested; the entry with an email stays")
    func byName() {
        let short = Self.person("Andreas", meetings: 3)
        let full = Self.person("Andreas Fuchs", email: "andreas@example.com")
        let other = Self.person("Andrea Berg")

        let found = PeopleDuplicates.suggestions(people: [short, full, other], voices: [:], dismissed: [])

        #expect(found.count == 1)
        #expect(found.first?.keep.id == full.id)
        #expect(found.first?.merge.id == short.id)
        #expect(found.first?.reason == .name)
    }

    @Test("People who sound alike are suggested, unless dismissed")
    func byVoice() throws {
        let short = Self.person("Mo")
        let mohamed = Self.person("Mohamed Abdel Aal", email: "m@example.com")
        let tom = Self.person("Tom")
        let voices: [UUID: [Float]] = try [
            short.id: #require(PeopleDuplicates.average([[1, 0.2, 0]])),
            mohamed.id: #require(PeopleDuplicates.average([[1, 0.1, 0]])),
            tom.id: #require(PeopleDuplicates.average([[0, 0, 1]]))
        ]

        let found = PeopleDuplicates.suggestions(people: [short, mohamed, tom], voices: voices, dismissed: [])
        #expect(found.map(\.merge.id) == [short.id])
        #expect(found.first?.keep.id == mohamed.id)
        #expect(found.first?.reason == .voice)

        let dismissed = Set(found.map(\.id))
        #expect(PeopleDuplicates.suggestions(people: [short, mohamed, tom], voices: voices, dismissed: dismissed).isEmpty)
    }

    @Test("Names agree ignoring case and accents, not on different first names")
    func namesAgree() {
        #expect(PeopleDuplicates.namesAgree("Ines", "ines nadj"))
        #expect(PeopleDuplicates.namesAgree("José Díaz", "jose diaz"))
        #expect(!PeopleDuplicates.namesAgree("Robert Schmidtke", "Daniel"))
        #expect(!PeopleDuplicates.namesAgree("Max Müller", "Max Weber"))
    }
}
