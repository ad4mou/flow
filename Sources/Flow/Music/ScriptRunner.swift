import Foundation

/// Runs AppleScript against Music.app in-process with `NSAppleScript`.
///
/// `NSAppleScript` isn't thread-safe, so every call goes through one serial
/// queue. Compiled scripts are cached by source text, so repeated commands
/// (play/pause, next, …) skip compilation and take a few milliseconds.
final class ScriptRunner: @unchecked Sendable {
    struct ScriptError: LocalizedError {
        let message: String
        let number: Int
        var errorDescription: String? { "\(message) (\(number))" }
    }

    static let shared = ScriptRunner()

    private let queue = DispatchQueue(label: "flow.applescript", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:]

    /// Runs `source` and returns the result descriptor's string value (or "").
    @discardableResult
    func run(_ source: String) async throws -> String {
        try await execute(source) { $0.stringValue ?? "" }
    }

    /// Runs `source` and returns the raw data of the result (used for artwork).
    func runData(_ source: String) async throws -> Data? {
        try await execute(source) { descriptor in
            descriptor.descriptorType == typeNull ? nil : descriptor.data
        }
    }

    private func execute<T: Sendable>(
        _ source: String,
        transform: @escaping @Sendable (NSAppleEventDescriptor) -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                let script = self.compiledScript(for: source)
                var errorInfo: NSDictionary?
                let result = script.executeAndReturnError(&errorInfo)
                if let errorInfo {
                    let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "AppleScript error"
                    let number = errorInfo[NSAppleScript.errorNumber] as? Int ?? 0
                    continuation.resume(throwing: ScriptError(message: message, number: number))
                } else {
                    continuation.resume(returning: transform(result))
                }
            }
        }
    }

    /// Must be called on `queue`.
    private func compiledScript(for source: String) -> NSAppleScript {
        if let script = compiled[source] { return script }
        let script = NSAppleScript(source: source)!
        script.compileAndReturnError(nil)
        // Scripts with IDs baked in are one-offs; cap the cache so it can't grow forever.
        if compiled.count > 300 { compiled.removeAll() }
        compiled[source] = script
        return script
    }
}

extension String {
    /// Escapes a value for use inside an AppleScript string literal.
    var appleScriptQuoted: String {
        "\"" + replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
