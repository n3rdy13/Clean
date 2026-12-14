import Foundation
import SwiftUI

/// Simple on-device log. The signing profile allows no debugger,
/// so this is how problems get diagnosed: view it in Settings > Log and export it.
@MainActor
final class AppLog: ObservableObject {
    static let shared = AppLog()

    @Published private(set) var lines: [String] = []
    let fileURL: URL

    private let maxLines = 1000
    private let formatter: DateFormatter

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = docs.appendingPathComponent("clean-log.txt")
        formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            let all = text.split(separator: "\n").map(String.init)
            lines = Array(all.suffix(maxLines))
        }
    }

    func add(_ message: String) {
        let line = "\(formatter.string(from: Date()))  \(message)"
        lines.append(line)
        if lines.count > maxLines {
            lines.removeFirst(lines.count - maxLines)
        }
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: fileURL)
        }
    }

    func clear() {
        lines.removeAll()
        try? FileManager.default.removeItem(at: fileURL)
        add("Log cleared")
    }
}
