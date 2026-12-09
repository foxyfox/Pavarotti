import DataStore
import Foundation

/// Pavarotti: two entries that are probably one human, with the one to keep.
public struct DuplicateSuggestion: Sendable, Equatable, Identifiable {
    public enum Reason: Sendable, Equatable {
        /// One name is only the other's first name, or both names are the same.
        case name
        /// Their named speakers sound alike.
        case voice
    }

    /// The entry that stays and takes the other's meetings.
    public let keep: PersonData
    /// The entry that is joined into `keep`.
    public let merge: PersonData
    public let reason: Reason

    public var id: String {
        Self.key(keep.id, merge.id)
    }

    /// The same for both orders of the pair.
    static func key(_ lhs: UUID, _ rhs: UUID) -> String {
        [lhs.uuidString, rhs.uuidString].sorted().joined(separator: "|")
    }
}

/// Pavarotti: finds entries that are probably the same human, by name and by voice.
public enum PeopleDuplicates {
    /// Voices this alike (cosine distance) are suggested as one person. Confirmed same
    /// person is at most 0.32 apart, the closest different people 0.62 (calibration.md);
    /// a person's average voice sits tighter than single meetings.
    static let voiceDistance: Float = 0.3

    /// The user defaults key of the pairs the user said are different people.
    public static let dismissedKey = "pavarotti.people.notDuplicates"

    /// The suggestions for `people`, whose voices are `voices` (one average per person),
    /// leaving out the pairs in `dismissed`. Each entry is suggested at most once.
    static func suggestions(
        people: [PersonOverviewData], voices: [UUID: [Float]], dismissed: Set<String>
    ) -> [DuplicateSuggestion] {
        var result: [DuplicateSuggestion] = []
        var used: Set<UUID> = []
        let entries = people.filter { PersonNames.isRealName($0.person.name) }
        for (index, lhs) in entries.enumerated() {
            for rhs in entries.dropFirst(index + 1) {
                guard !used.contains(lhs.id), !used.contains(rhs.id),
                      !dismissed.contains(DuplicateSuggestion.key(lhs.id, rhs.id))
                else { continue }
                let reason: DuplicateSuggestion.Reason
                if namesAgree(lhs.person.name, rhs.person.name) {
                    reason = .name
                } else if let left = voices[lhs.id], let right = voices[rhs.id],
                          let distance = distance(left, right), distance <= voiceDistance
                {
                    reason = .voice
                } else {
                    continue
                }
                let (keep, merge) = preferred(lhs, over: rhs) ? (lhs, rhs) : (rhs, lhs)
                result.append(DuplicateSuggestion(keep: keep.person, merge: merge.person, reason: reason))
                used.formUnion([lhs.id, rhs.id])
            }
        }
        return result
    }

    /// Loads the people, their voices (named speakers with enough speech, and voices
    /// taken over from TypeWhisper) and the dismissed pairs, and returns the suggestions.
    public static func load(
        store: DataStore, imported: ImportedVoiceStore?, defaults: UserDefaults = .standard
    ) async throws -> [DuplicateSuggestion] {
        let people = try await store.peopleOverview()
        var vectors = try await store.confirmedVoiceprints(
            kind: .raw, minimumSeconds: VoiceTraining.minimumSpeechSeconds
        )
        for voice in imported?.load() ?? [] {
            guard let personID = voice.personID else { continue }
            vectors[personID, default: []].append(voice.vector)
        }
        let voices = vectors.compactMapValues(average)
        let dismissed = Set(defaults.stringArray(forKey: dismissedKey) ?? [])
        return suggestions(people: people, voices: voices, dismissed: dismissed)
    }

    /// Remembers that `suggestion`'s two entries are different people.
    public static func dismiss(_ suggestion: DuplicateSuggestion, defaults: UserDefaults = .standard) {
        var dismissed = defaults.stringArray(forKey: dismissedKey) ?? []
        dismissed.append(suggestion.id)
        defaults.set(dismissed, forKey: dismissedKey)
    }

    // MARK: - Private

    /// The same name, or one name is a single word that is the other's first name, such
    /// as "Andreas" and "Andreas Fuchs". Case and accents are ignored.
    static func namesAgree(_ lhs: String, _ rhs: String) -> Bool {
        let left = words(lhs), right = words(rhs)
        guard !left.isEmpty, !right.isEmpty else { return false }
        if left == right { return true }
        if left.count == 1, right.count > 1 { return left[0] == right[0] }
        if right.count == 1, left.count > 1 { return right[0] == left[0] }
        return false
    }

    private static func words(_ name: String) -> [String] {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: { $0 == " " || $0 == "," })
            .map(String.init)
    }

    /// Whether `lhs` should stay: the one with an email, else with more named meetings,
    /// else with the longer name.
    private static func preferred(_ lhs: PersonOverviewData, over rhs: PersonOverviewData) -> Bool {
        let lhsEmail = !(lhs.person.email ?? "").isEmpty, rhsEmail = !(rhs.person.email ?? "").isEmpty
        if lhsEmail != rhsEmail { return lhsEmail }
        if lhs.person.isCurrentUser != rhs.person.isCurrentUser { return lhs.person.isCurrentUser }
        if lhs.speakers.count != rhs.speakers.count { return lhs.speakers.count > rhs.speakers.count }
        return lhs.person.name.count >= rhs.person.name.count
    }

    /// The normalized mean of `vectors` of the most common length, or `nil`.
    static func average(_ vectors: [[Float]]) -> [Float]? {
        let counts = Dictionary(grouping: vectors, by: \.count)
        guard let group = counts.max(by: { $0.value.count < $1.value.count })?.value,
              let dimension = group.first?.count, dimension > 0
        else { return nil }
        var sum = [Float](repeating: 0, count: dimension)
        for vector in group {
            guard let unit = normalized(vector) else { continue }
            for index in 0 ..< dimension {
                sum[index] += unit[index]
            }
        }
        return normalized(sum)
    }

    private static func normalized(_ vector: [Float]) -> [Float]? {
        let norm = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard norm > 0, norm.isFinite else { return nil }
        return vector.map { $0 / norm }
    }

    /// Cosine distance of two unit vectors, or `nil` when their lengths differ.
    private static func distance(_ lhs: [Float], _ rhs: [Float]) -> Float? {
        guard lhs.count == rhs.count else { return nil }
        return 1 - zip(lhs, rhs).reduce(0) { $0 + $1.0 * $1.1 }
    }
}
