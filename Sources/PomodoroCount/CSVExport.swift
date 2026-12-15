import Foundation

// MARK: - Export

@MainActor
extension AppModel {

    /// The whole history as CSV, one row per pomodoro, oldest first. Lossless,
    /// so a spreadsheet can group it however the reader likes.
    ///
    /// `minutes` is empty for a record written before lengths were kept. The
    /// app prices those at the current Focus setting when it shows hours, but
    /// that is a reading, not a fact about the record — and a column that
    /// mixed the two could not be told apart again by whoever opens the file.
    func csvExport() -> String {
        let formatter = ISO8601DateFormatter()
        var lines = ["timestamp,source,category,minutes"]
        for record in records.sorted(by: { $0.at < $1.at }) {
            lines.append([formatter.string(from: record.at),
                          record.source,
                          record.category ?? settings.fallbackName,
                          record.minutes.map(String.init) ?? ""]
                .map(Self.csvField)
                .joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// `source` comes from a file the user can edit by hand, so quote defensively.
    private static func csvField(_ value: String) -> String {
        guard value.contains(where: { ",\"\n\r".contains($0) }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Suggested filename for an export.
    var csvFilename: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "pomodoro-count-\(formatter.string(from: Date())).csv"
    }
}
