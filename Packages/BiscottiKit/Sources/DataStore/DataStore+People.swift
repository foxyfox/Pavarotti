import Foundation
import SwiftData

// MARK: - Pavarotti: the people page

/// One meeting in which a person is named as a speaker.
public struct PersonSpeakerData: Sendable, Equatable, Identifiable {
    public let meetingID: UUID
    public let meetingTitle: String
    public let meetingDate: Date
    public let transcriptID: UUID
    /// The transcript's speakers named as the person, ascending.
    public let speakerIDs: [Int]
    /// Their speech together, in seconds, as speaker detection measured it.
    public let seconds: Double
    /// Whether a human set the name (it then teaches the voice) or the AI guessed it.
    public let userSet: Bool

    public var id: String {
        "\(transcriptID.uuidString)-\(speakerIDs.first ?? 0)"
    }

    public init(
        meetingID: UUID, meetingTitle: String, meetingDate: Date, transcriptID: UUID,
        speakerIDs: [Int], seconds: Double, userSet: Bool
    ) {
        self.meetingID = meetingID
        self.meetingTitle = meetingTitle
        self.meetingDate = meetingDate
        self.transcriptID = transcriptID
        self.speakerIDs = speakerIDs
        self.seconds = seconds
        self.userSet = userSet
    }
}

/// A person with the meetings in which they are named as a speaker.
public struct PersonOverviewData: Sendable, Equatable, Identifiable {
    public let person: PersonData
    /// Newest first.
    public let speakers: [PersonSpeakerData]

    public var id: UUID {
        person.id
    }

    public init(person: PersonData, speakers: [PersonSpeakerData]) {
        self.person = person
        self.speakers = speakers
    }
}

public extension DataStore {
    /// Everyone, by name, with the meetings (preferred transcripts) that name them as a
    /// speaker. The calendar's user is marked.
    func peopleOverview() throws -> [PersonOverviewData] {
        let user = try Set(context.fetch(FetchDescriptor<CalendarSnapshot>()).compactMap(\.currentUserPersonID))
        var speakers: [UUID: [PersonSpeakerData]] = [:]
        for meeting in try context.fetch(FetchDescriptor<Meeting>()) {
            guard let preferredID = meeting.preferredTranscriptID,
                  let record = meeting.transcripts.first(where: { $0.id == preferredID })
            else { continue }
            var seconds: [Int: Double] = [:]
            for voiceprint in record.voiceprints where voiceprint.kindRaw == VoiceprintKind.raw.rawValue {
                seconds[voiceprint.speakerID] = voiceprint.speakingDuration
            }
            var byPerson: [UUID: [(Int, SpeakerAssignmentEntry)]] = [:]
            for (speakerID, entry) in record.speakerAssignments {
                byPerson[entry.personID, default: []].append((speakerID, entry))
            }
            for (personID, entries) in byPerson {
                let speakerIDs = entries.map(\.0).sorted()
                speakers[personID, default: []].append(PersonSpeakerData(
                    meetingID: meeting.id, meetingTitle: meeting.title,
                    meetingDate: meeting.startDate ?? meeting.createdAt, transcriptID: record.id,
                    speakerIDs: speakerIDs, seconds: speakerIDs.reduce(0) { $0 + (seconds[$1] ?? 0) },
                    userSet: entries.contains { $0.1.userSet }
                ))
            }
        }
        return try context.fetch(FetchDescriptor<Person>())
            .map { person in
                PersonOverviewData(
                    person: PersonData(
                        id: person.id, name: person.name, email: person.email,
                        isCurrentUser: user.contains(person.id)
                    ),
                    speakers: (speakers[person.id] ?? []).sorted { $0.meetingDate > $1.meetingDate }
                )
            }
            .sorted { $0.person.name.localizedStandardCompare($1.person.name) == .orderedAscending }
    }
}
