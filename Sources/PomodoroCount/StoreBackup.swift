import Foundation

/// Names for the copies of `data.json` kept beside it when a load meets a
/// store from a newer build. Pure, so the names `load()` writes and looks for
/// are tested without touching a disk.
///
/// The danger these names exist to avoid is the downgrade round trip. A
/// version-1 build opening a v2 file copies it to the fixed name
/// `data-v2-backup.json`, then saves v1 and drops every record's length. This
/// build reopens that file and saves v2 again, its earlier lengths now nil.
/// The next version-1 run copies *that* file to the same fixed name, over the
/// first copy — and the only record of those lengths is gone. A fixed name
/// protects one downgrade; the second one destroys what the first kept.
enum StoreBackup {

    /// The name this build gives a backup: timestamped, like an unreadable
    /// file's, so no later backup can land on an earlier one.
    static func timestampedName(schemaVersion: Int, at date: Date) -> String {
        "data-v\(schemaVersion)-\(Int(date.timeIntervalSince1970))-backup.json"
    }

    /// The name builds before this one gave a newer-schema backup. Never
    /// change it: those builds are shipped and still write it, and this exact
    /// spelling is how this build recognises what they left.
    static func fixedName(schemaVersion: Int) -> String {
        "data-v\(schemaVersion)-backup.json"
    }

    /// The schema versions an older build may have backed up under a fixed
    /// name that this build understands in full: from 2 (the oldest build is
    /// version 1, and only backs up a file newer than itself) up to `current`.
    /// Anything above `current` is a newer build's business, not this one's.
    static func versionsOlderBuildsMayHaveBackedUp(current: Int) -> [Int] {
        guard current >= 2 else { return [] }
        return Array(2...current)
    }

    /// `versionsOlderBuildsMayHaveBackedUp` as the file names to look for.
    static func fixedNamesOlderBuildsMayHaveLeft(current: Int) -> [String] {
        versionsOlderBuildsMayHaveBackedUp(current: current).map(fixedName(schemaVersion:))
    }
}
