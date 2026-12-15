import os

/// Unified logging. View with:
/// `log stream --predicate 'subsystem == "com.adamdamou.flow"' --level debug`
enum Log {
    static let music = Logger(subsystem: "com.adamdamou.flow", category: "music")
}
