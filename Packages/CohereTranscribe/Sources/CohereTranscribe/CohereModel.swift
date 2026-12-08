import Foundation

/// One speech model the local CrispASR runtime can serve.
///
/// Cohere Transcribe 2 and its Nano variant (December 2026), four quantizations of the
/// older Cohere Transcribe 03-2026, plus NVIDIA's much smaller Parakeet TDT 0.6B v3. All run
/// on Metal through CrispASR. ``recommended`` is Transcribe 2 at Q5_0: per its model card
/// it has about 40 % fewer errors in German than 03-2026, at a smaller file.
public struct CohereModel: Sendable, Hashable, Identifiable {
    /// The CrispASR backend that runs a model.
    public enum Backend: String, Sendable, Hashable {
        /// Cohere Transcribe. It needs the language up front, which Silero detects, and
        /// gets exact word times from the separate aligner.
        case cohere
        /// NVIDIA Parakeet TDT. It detects the language and times the words itself.
        case parakeet
        /// Cohere Transcribe 2 and 2 Nano. They detect the language and time the words
        /// themselves, and need CrispASR 0.8.57 or later.
        case cohereV2 = "cohere_v2"

        /// Whether word times for meetings come from the separate aligner.
        public var usesWordAligner: Bool {
            self == .cohere
        }

        /// Whether the model finds the language on its own, so the server's Silero
        /// language ID is not needed.
        public var detectsLanguage: Bool {
            self != .cohere
        }

        /// Whether the model writes in the language it is asked for. Parakeet ignores the
        /// requested language and writes what it hears, so asking again in another
        /// language changes nothing.
        public var followsRequestedLanguage: Bool {
            self != .parakeet
        }

        /// The CrispASR runtime that runs the model. Cohere 03-2026 and Parakeet stay on
        /// the release they were tested with.
        public var runtime: CohereAsset {
            self == .cohereV2 ? CohereAssetCatalog.currentRuntime : CohereAssetCatalog.runtime
        }

        /// The languages the model transcribes, as ISO 639-1 codes, from the model cards.
        public var languages: [String] {
            switch self {
            case .cohere, .cohereV2:
                ["en", "fr", "de", "it", "es", "pt", "el", "nl", "pl", "zh", "ja", "ko", "vi", "ar"]
            case .parakeet:
                [
                    "bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu", "it",
                    "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk"
                ]
            }
        }
    }

    /// Stable ID, also sent to the server as the model name.
    public let id: String
    public let displayName: String
    public let asset: CohereAsset
    public let backend: Backend

    /// Cohere Transcribe 2 (2B) at Q5_0, the recommended model.
    public static let transcribe2 = CohereModel(
        id: "cohere-transcribe-2-q5_0",
        displayName: String(localized: "Cohere Transcribe 2 (Q5_0, recommended)"),
        asset: CohereAssetCatalog.transcribe2Asset(
            file: "cohere-transcribe-2-q5_0.gguf",
            size: 1_517_371_360,
            sha256: "8d2d99e7e25647aba22f24abed561cf3effb0c8696d878bd81cb24a35c8b3d2d"
        ),
        backend: .cohereV2
    )

    public static let transcribe2Maximum = CohereModel(
        id: "cohere-transcribe-2-q8_0",
        displayName: String(localized: "Cohere Transcribe 2, maximum precision (Q8_0)"),
        asset: CohereAssetCatalog.transcribe2Asset(
            file: "cohere-transcribe-2-q8_0.gguf",
            size: 2_313_732_064,
            sha256: "4f9e7fa9b5af1f4f993d6984f2218ffa38502a8578dc821f99aecefbea561820"
        ),
        backend: .cohereV2
    )

    /// Transcribe 2 Nano (450M parameters) at Q8_0: a third of the 2B's size and still
    /// more accurate in German than Cohere 03-2026, for Macs with little memory.
    public static let nano = CohereModel(
        id: "cohere-transcribe-2-nano-q8_0",
        displayName: String(localized: "Cohere Transcribe 2 Nano (for older Macs)"),
        asset: CohereAssetCatalog.transcribe2Asset(
            file: "cohere-transcribe-2-nano-q8_0.gguf",
            size: 504_498_240,
            sha256: "190d17c4cc5eb57cea55d4b8dae41ec1c033c6f7e8a7bd1efcd526d0cc4e9037",
            repository: CohereAssetCatalog.nanoRepository,
            revision: CohereAssetCatalog.nanoRevision
        ),
        backend: .cohereV2
    )

    /// The smallest file of all: Transcribe 2 Nano at Q4_K.
    public static let nanoSmallest = CohereModel(
        id: "cohere-transcribe-2-nano-q4_k",
        displayName: String(localized: "Cohere Transcribe 2 Nano, smallest (Q4_K)"),
        asset: CohereAssetCatalog.transcribe2Asset(
            file: "cohere-transcribe-2-nano-q4_k.gguf",
            size: 283_641_920,
            sha256: "8371a9b6f043166d2775094de78bf070f949959abb5739be247c5300b8deb3b6",
            repository: CohereAssetCatalog.nanoRepository,
            revision: CohereAssetCatalog.nanoRevision
        ),
        backend: .cohereV2
    )

    /// Parakeet TDT 0.6B v3: about a quarter of Cohere's size and much faster, for older
    /// Macs. Its German is likely a little less accurate than Cohere's.
    public static let small = CohereModel(
        id: "parakeet-tdt-0.6b-v3-q4_k",
        displayName: String(localized: "Small (Parakeet 0.6B, for older Macs)"),
        asset: CohereAssetCatalog.modelAsset(
            file: "parakeet-tdt-0.6b-v3-q4_k.gguf",
            size: 417_894_912,
            sha256: "addef407ab841eef45739e78920fd8c00e63f78eaa823c490e600e0ab58080a1",
            repository: CohereAssetCatalog.parakeetRepository,
            revision: CohereAssetCatalog.parakeetRevision
        ),
        backend: .parakeet
    )

    /// The repository's newer Q4_K, about 220 MB smaller than the one TypeWhisper used.
    public static let compact = CohereModel(
        id: "cohere-transcribe-03-2026-q4_k",
        displayName: String(localized: "Cohere Transcribe 1, compact (Q4_K)"),
        asset: CohereAssetCatalog.modelAsset(
            file: "cohere-transcribe-q4_k.gguf",
            size: 1_289_178_240,
            sha256: "116f4c4f7ff1b03997100d3a097e13fecd84350555b9979867b241cd6803e4f5",
            revision: CohereAssetCatalog.compactRevision
        ),
        backend: .cohere
    )

    public static let fast = CohereModel(
        id: "cohere-transcribe-03-2026-q5_0",
        displayName: String(localized: "Cohere Transcribe 1, fast (Q5_0)"),
        asset: CohereAssetCatalog.modelAsset(
            file: "cohere-transcribe-q5_0.gguf",
            size: 1_738_722_944,
            sha256: "a09696c5cc2ed5052bf290c4f2beb35abc69c0d6986842042d92bebb22c9184e"
        ),
        backend: .cohere
    )

    public static let precise = CohereModel(
        id: "cohere-transcribe-03-2026-q6_k",
        displayName: String(localized: "Cohere Transcribe 1, higher precision (Q6_K)"),
        asset: CohereAssetCatalog.modelAsset(
            file: "cohere-transcribe-q6_k.gguf",
            size: 1_981_355_648,
            sha256: "0ad2634e0ba34efa38a47d4fd4cf34d7a2d738d8486d83b8d5a178f823109c52"
        ),
        backend: .cohere
    )

    public static let maximum = CohereModel(
        id: "cohere-transcribe-03-2026-q8_0",
        displayName: String(localized: "Cohere Transcribe 1, maximum precision (Q8_0, experimental)"),
        asset: CohereAssetCatalog.modelAsset(
            file: "cohere-transcribe-q8_0.gguf",
            size: 2_423_803_520,
            sha256: "c8620cb182a7c04e311e6c24e478b94f7ecd7f1b5230bf39fffa8daf94644f51"
        ),
        backend: .cohere
    )

    public static let all: [CohereModel] = [
        transcribe2, transcribe2Maximum, nano, nanoSmallest, small, compact, fast, precise, maximum
    ]

    public static let recommended = transcribe2

    /// The languages the model transcribes, as ISO 639-1 codes.
    public var languages: [String] {
        backend.languages
    }

    /// Whether the model can transcribe in `language`; automatic always works.
    public func supports(_ language: TranscriptionLanguage) -> Bool {
        language.code.map { languages.contains($0) } ?? true
    }

    /// Looks a model up by ``id``.
    public static func model(id: String) -> CohereModel? {
        all.first { $0.id == id }
    }
}
