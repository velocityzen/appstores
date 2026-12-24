/// A platform an app version or build is for.
public enum Platform: Sendable, Hashable, Codable {
    case iOS
    case macOS
    case tvOS
    case visionOS
    /// One Apple added since, by its API name.
    case other(String)

    /// Reads Apple's name, or its own ``name``, which it encodes as.
    init(apiName: String) {
        switch apiName {
            case "IOS", "iOS": self = .iOS
            case "MAC_OS", "macOS": self = .macOS
            case "TV_OS", "tvOS": self = .tvOS
            case "VISION_OS", "visionOS": self = .visionOS
            default: self = .other(apiName)
        }
    }

    public var name: String {
        switch self {
            case .iOS: "iOS"
            case .macOS: "macOS"
            case .tvOS: "tvOS"
            case .visionOS: "visionOS"
            case .other(let name): name
        }
    }

    public init(from decoder: any Decoder) throws {
        self.init(apiName: try decoder.singleValueContainer().decode(String.self))
    }

    /// Encodes as its name: `iOS`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}
