import AppCore
import DataStore
import DesignSystem
import Intelligence
import SwiftUI

/// Pavarotti: everyone Pavarotti knows, in one place. Shows which meetings teach a
/// person's voice, lets the user take a wrong name back, and suggests entries that are
/// the same human.
struct PeopleSettingsSection: View {
    let appCore: AppCore

    @State private var people: [PersonOverviewData] = []
    @State private var duplicates: [DuplicateSuggestion] = []
    @State private var expanded: Set<UUID> = []
    @State private var loaded = false
    /// People with a voice taken over from TypeWhisper.
    @State private var importedVoices: Set<UUID> = []

    var body: some View {
        Group {
            if !duplicates.isEmpty {
                Section {
                    ForEach(duplicates) { duplicateRow($0) }
                } header: {
                    Text("Probably the same person")
                }
            }
            Section {
                if loaded, people.isEmpty {
                    Text("Nobody yet. People appear when the calendar invites them or you name a speaker.")
                        .foregroundStyle(Tokens.secondaryText)
                }
                ForEach(people) { personRow($0) }
            } header: {
                Text("People")
            } footer: {
                Text("A voice is learned only from speakers you named yourself who spoke for at least 15 seconds. Names the AI suggests show a question mark in the meeting until you confirm them.")
                    .font(Tokens.metadataFont)
                    .foregroundStyle(Tokens.secondaryText)
            }
        }
        .task { await reload() }
    }

    // MARK: - Rows

    private func duplicateRow(_ suggestion: DuplicateSuggestion) -> some View {
        HStack(spacing: Tokens.spacingSM) {
            VStack(alignment: .leading, spacing: Tokens.spacingXS) {
                Text("\(suggestion.merge.name) and \(suggestion.keep.name)")
                Text(suggestion.reason == .voice ? String(localized: "Their voices sound alike.") : String(localized: "The names match."))
                    .font(Tokens.metadataFont)
                    .foregroundStyle(Tokens.secondaryText)
            }
            Spacer()
            Button("Not the Same") {
                PeopleDuplicates.dismiss(suggestion)
                Task { await reload() }
            }
            Button("Merge into \(suggestion.keep.name)") {
                Task {
                    try? await appCore.mergePerson(suggestion.merge.id, into: suggestion.keep.id)
                    await reload()
                }
            }
            .help(Text("\(suggestion.merge.name) is joined into \(suggestion.keep.name): meetings, speakers and email move over."))
        }
    }

    private func personRow(_ overview: PersonOverviewData) -> some View {
        DisclosureGroup(isExpanded: expandedBinding(overview.id)) {
            if overview.speakers.isEmpty {
                Text("Not named as a speaker in any meeting yet.")
                    .font(Tokens.metadataFont)
                    .foregroundStyle(Tokens.secondaryText)
            }
            ForEach(overview.speakers) { speakerRow($0, of: overview.person) }
        } label: {
            HStack(spacing: Tokens.spacingSM) {
                Avatar(person: AvatarPerson(displayName: overview.person.name, email: overview.person.email), size: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(overview.person.isCurrentUser ? String(localized: "\(overview.person.name) (you)") : overview.person.name)
                    if let email = overview.person.email, !email.isEmpty {
                        Text(email)
                            .font(Tokens.metadataFont)
                            .foregroundStyle(Tokens.secondaryText)
                    }
                }
                Spacer()
                Text(voiceSummary(overview))
                    .font(Tokens.metadataFont)
                    .foregroundStyle(Tokens.secondaryText)
                mergeMenu(for: overview.person)
            }
        }
    }

    private func speakerRow(_ speaker: PersonSpeakerData, of person: PersonData) -> some View {
        HStack(spacing: Tokens.spacingSM) {
            VStack(alignment: .leading, spacing: 1) {
                Button(speaker.meetingTitle) { appCore.select(speaker.meetingID) }
                    .buttonStyle(.link)
                    .lineLimit(1)
                Text(speakerDetail(speaker))
                    .font(Tokens.metadataFont)
                    .foregroundStyle(Tokens.secondaryText)
            }
            Spacer()
            Button("Not \(person.name)") {
                Task {
                    for speakerID in speaker.speakerIDs {
                        try? await appCore.store.setSpeakerAssignment(
                            speakerID: speakerID, personID: nil, for: speaker.transcriptID
                        )
                    }
                    appCore.meetingNoteSourceChanged(meetingID: speaker.meetingID)
                    await reload()
                }
            }
            .help(Text("Removes the name from this speaker, so their voice no longer counts for \(person.name)."))
        }
    }

    private func mergeMenu(for person: PersonData) -> some View {
        Menu {
            ForEach(people.filter { $0.id != person.id }) { other in
                Button(other.person.email.map { "\(other.person.name) (\($0))" } ?? other.person.name) {
                    Task {
                        try? await appCore.mergePerson(person.id, into: other.id)
                        await reload()
                    }
                }
            }
        } label: {
            Text("Merge Into")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(Text("\(person.name) is the same human as the chosen entry: meetings, speakers and email move over."))
    }

    // MARK: - Text

    private func voiceSummary(_ overview: PersonOverviewData) -> String {
        let teaching = overview.speakers.count(where: { $0.userSet && $0.seconds >= 15 })
        let imported = importedVoices.contains(overview.id)
        if overview.speakers.isEmpty {
            return imported ? String(localized: "Voice from TypeWhisper") : String(localized: "No voice yet")
        }
        let meetings = String(localized: "Voice from \(teaching) of \(overview.speakers.count) meetings")
        return imported ? String(localized: "\(meetings) and TypeWhisper") : meetings
    }

    private func speakerDetail(_ speaker: PersonSpeakerData) -> String {
        let date = speaker.meetingDate.formatted(date: .abbreviated, time: .omitted)
        let seconds = Duration.seconds(speaker.seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
        let source = speaker.userSet ? String(localized: "named by you") : String(localized: "suggested by the AI")
        return "\(date) · \(seconds) · \(source)"
    }

    private func expandedBinding(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(id) },
            set: { isOn in
                if isOn { expanded.insert(id) } else { expanded.remove(id) }
            }
        )
    }

    // MARK: - Loading

    private func reload() async {
        people = await (try? appCore.store.peopleOverview()) ?? []
        importedVoices = Set(appCore.intelligence.importedVoices?.load().compactMap(\.personID) ?? [])
        duplicates = await (try? PeopleDuplicates.load(
            store: appCore.store, imported: appCore.intelligence.importedVoices
        )) ?? []
        loaded = true
    }
}
