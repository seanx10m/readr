import Foundation
import os

/// A plain-text trace at ~/Library/Logs/Readr/readr.log, for bug reports: anyone can
/// `tail` it, no admin rights or `log stream` needed. Also mirrored to the unified log
/// at the default level (subsystem com.seanmuse.readr) so `log show` keeps it.
/// The file is trimmed to its newest half once it passes 1 MB.
public enum DebugLog {
    public static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Readr", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("readr.log")
    }()

    private static let queue = DispatchQueue(label: "com.seanmuse.readr.debuglog")
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    /// `category` names the feature or component: "speak", "pacer", "read-along".
    public static func write(_ category: String, _ message: String) {
        let now = Date()
        Logger(subsystem: "com.seanmuse.readr", category: category).notice("\(message, privacy: .public)")
        queue.async {
            let line = "\(stamp.string(from: now)) [\(category)] \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            if let h = try? FileHandle(forWritingTo: url) {
                defer { try? h.close() }
                let size = (try? h.seekToEnd()) ?? 0
                if size > 1_000_000 { trim() } else { try? h.write(contentsOf: data); return }
            }
            if FileManager.default.fileExists(atPath: url.path),
               let h = try? FileHandle(forWritingTo: url) {
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: data)
                try? h.close()
            } else {
                try? data.write(to: url)
            }
        }
    }

    private static func trim() {
        guard let data = try? Data(contentsOf: url) else { return }
        try? data.suffix(data.count / 2).write(to: url)
    }
}
