import FP

/// One part of an app's status: what was read, or why it could not be. A key without access to
/// sales can still show crashes, so one part's failure is not the whole status's.
public struct Reading<Value: Sendable>: Sendable {
    public let result: Result<Value, StoreError>

    public init(_ result: Result<Value, StoreError>) {
        self.result = result
    }

    public var value: Value? {
        try? result.get()
    }

    public var error: StoreError? {
        result.match({ _ in nil }, { $0 })
    }
}

extension Reading: Equatable where Value: Equatable {}

/// Encodes as the value, or as `{"unavailable": "why"}`.
extension Reading: Encodable where Value: Encodable {
    enum CodingKeys: CodingKey {
        case unavailable
    }

    public func encode(to encoder: any Encoder) throws {
        switch result {
            case .success(let value):
                try value.encode(to: encoder)
            case .failure(let error):
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(error.localizedDescription, forKey: .unavailable)
        }
    }
}
