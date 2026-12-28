import Foundation

/// A structured record of the result returned by an Apple framework. Keep
/// framework rejection separate from local adapter preconditions: Boolean APIs
/// that do not return NSError must be reported as the exact false result.
struct NativeExecutionFailure: Error, LocalizedError, Codable, Sendable {
    enum Origin: String, Codable, Sendable {
        case frameworkRejection
        case frameworkError
        case frameworkUnavailable
    }

    let origin: Origin
    let component: String
    let operation: String
    let stage: String
    let result: String
    let nativeError: NativeErrorEvidence?
    let requestedSettings: [String: String]
    /// Nil means the framework did not report resolved settings. Never copy
    /// requested values here just to make the report look complete.
    let resolvedSettings: [String: String]?
    let sourceFormat: [String: String]
    let destinationFormat: [String: String]

    static func rejected(component: String, operation: String, stage: String,
                         result: String, requested: [String: String] = [:],
                         resolved: [String: String]? = nil, source: [String: String] = [:],
                         destination: [String: String] = [:]) -> Self {
        Self(origin: .frameworkRejection, component: component, operation: operation,
             stage: stage, result: result, nativeError: nil, requestedSettings: requested,
             resolvedSettings: resolved, sourceFormat: source, destinationFormat: destination)
    }

    static func failed(component: String, operation: String, stage: String, error: Error,
                       requested: [String: String] = [:], resolved: [String: String]? = nil,
                       source: [String: String] = [:], destination: [String: String] = [:]) -> Self {
        Self(origin: .frameworkError, component: component, operation: operation, stage: stage,
             result: "threw an error", nativeError: NativeErrorEvidence(error),
             requestedSettings: requested, resolvedSettings: resolved,
             sourceFormat: source, destinationFormat: destination)
    }

    static func unavailable(component: String, operation: String, stage: String, reason: String,
                            requested: [String: String] = [:], source: [String: String] = [:],
                            destination: [String: String] = [:]) -> Self {
        Self(origin: .frameworkUnavailable, component: component, operation: operation, stage: stage,
             result: reason, nativeError: nil, requestedSettings: requested, resolvedSettings: nil,
             sourceFormat: source, destinationFormat: destination)
    }

    var errorDescription: String? {
        let detail = nativeError.map { "\($0.domain) (\($0.code)): \($0.localizedDescription)" }
            ?? "no NSError was supplied"
        return "\(component).\(operation) \(result) during \(stage); \(detail)."
    }
}

/// Bounded, redacted NSError evidence. Retain the native domain, code,
/// description and a short underlying-error chain without persisting paths,
/// credentials or arbitrary framework objects from userInfo.
final class NativeErrorEvidence: Codable, Sendable {
    let domain: String
    let code: Int
    let localizedDescription: String
    let userInfo: [String: String]
    let underlying: NativeErrorEvidence?

    init(_ error: Error, depth: Int = 0) {
        let value = error as NSError
        domain = value.domain
        code = value.code
        localizedDescription = Self.safe(value.localizedDescription)
            ?? "Framework error \(value.domain) (\(value.code))."
        var safeInfo: [String: String] = [:]
        for (rawKey, rawValue) in value.userInfo {
            let key = String(describing: rawKey)
            let lowered = key.lowercased()
            if lowered.contains("url") || lowered.contains("path") || lowered.contains("file") ||
                lowered.contains("password") || lowered.contains("token") || lowered.contains("secret") ||
                lowered.contains("credential") || lowered.contains("authorization") || lowered.contains("username") ||
                key == NSUnderlyingErrorKey { continue }
            let rendered: String?
            if let text = rawValue as? String { rendered = Self.safe(text) }
            else if let number = rawValue as? NSNumber { rendered = number.stringValue }
            else { rendered = nil }
            if let rendered { safeInfo[key] = String(rendered.prefix(512)) }
        }
        userInfo = safeInfo
        if depth < 5, let cause = value.userInfo[NSUnderlyingErrorKey] as? Error {
            underlying = NativeErrorEvidence(cause, depth: depth + 1)
        } else {
            underlying = nil
        }
    }

    private static func safe(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let sanitized = value.split(whereSeparator: \.isWhitespace).map { part -> String in
            let token = String(part)
            return token.contains("://") || token.hasPrefix("/") || token.contains("/Users/") || token.contains("/private/")
                ? "[redacted-path]" : token
        }.joined(separator: " ")
        return String(sanitized.prefix(1024))
    }
}
