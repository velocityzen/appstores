import Foundation

/// Everything that can go wrong while asking App Store Connect.
public enum StoreError: LocalizedError, Sendable, Equatable {
    /// A setting has a value that cannot be used, or a needed one is missing.
    case configuration(String)
    /// The data exists only once something is turned on; says what to do.
    case notSetUp(String)
    /// The private key could not be read or used.
    case key(String)
    case invalidURL(String)
    case transport(String)
    case unauthorized(String)
    case forbidden(String)
    case notFound(String)
    /// The hourly quota is spent.
    case rateLimited
    /// Too many requests too fast; worth retrying after a wait.
    case throttled(retryAfter: Duration?)
    case server(status: Int, message: String, retryAfter: Duration? = nil)
    case unexpectedStatus(Int, message: String)
    case decoding(String)
    case encoding(String)
    /// A downloaded report is not in the form Apple documents.
    case report(String)

    /// In words, with nothing in a server's message that a terminal would act on.
    public var errorDescription: String? {
        description.printable
    }

    private var description: String {
        switch self {
            case .configuration(let reason): "Configuration: \(reason)"
            case .notSetUp(let action): action
            case .key(let reason): "API key: \(reason)"
            case .invalidURL(let raw): "Invalid URL: \(raw)"
            case .transport(let reason): "Network error: \(reason)"
            case .unauthorized(let message): "App Store Connect rejected the API key: \(message)"
            case .forbidden(let message): "Access denied: \(message)"
            case .notFound(let message): "Not found: \(message)"
            case .rateLimited:
                "The API key's hourly request quota is spent; it frees up over the next hour."
            case .throttled: "Too many requests at once; try a lower --concurrency."
            case .server(let status, let message, _): "Server error \(status): \(message)"
            case .unexpectedStatus(let status, let message):
                "Unexpected response \(status): \(message)"
            case .decoding(let reason): "Could not read the response: \(reason)"
            case .encoding(let reason): "Could not encode output: \(reason)"
            case .report(let reason): "Could not read the report: \(reason)"
        }
    }

    /// Failures worth retrying: the next attempt may well succeed.
    public var isTransient: Bool {
        switch self {
            case .transport, .server, .throttled: true
            default: false
        }
    }

    /// How long the server asked to wait before retrying.
    public var retryAfter: Duration? {
        switch self {
            case .throttled(let retryAfter), .server(_, _, let retryAfter): retryAfter
            default: nil
        }
    }
}
