import Foundation
import Observation

/// What loaded and what failed, shown in the app (the Log button) so a test on the phone
/// shows exactly where something broke.
@MainActor
@Observable
final class TestLog {
    struct Line: Identifiable {
        let id = UUID()
        let time: Date
        let text: String
    }

    private(set) var lines: [Line] = []

    func add(_ text: String) {
        lines.append(Line(time: Date(), text: text))
        if lines.count > 300 { lines.removeFirst(lines.count - 300) }
    }

    /// All lines as plain text, for copying into a bug report.
    var text: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return lines.map { "\(f.string(from: $0.time))  \($0.text)" }.joined(separator: "\n")
    }
}
