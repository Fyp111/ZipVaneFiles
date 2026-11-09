import Foundation

/// Cached result of walking the browser root once: totals plus per-top-level
/// folder buckets, so a storage card can show "how much is archives vs. other".
public struct FileStorageSummary: Sendable, Equatable {
    public var totalBytes: Int64
    public var fileCount: Int
    public var folderCount: Int
    /// Bytes keyed by the first path component below the root.
    public var buckets: [String: Int64]
    /// Recursive content bytes for **every directory** below the root, keyed
    /// by absolute path. Directory inode sizes are meaningless (tens of bytes),
    /// so size sorting uses these totals instead.
    public var directoryBytes: [String: Int64]
    public var updated: Date?

    public init(
        totalBytes: Int64 = 0,
        fileCount: Int = 0,
        folderCount: Int = 0,
        buckets: [String: Int64] = [:],
        directoryBytes: [String: Int64] = [:],
        updated: Date? = nil
    ) {
        self.totalBytes = totalBytes
        self.fileCount = fileCount
        self.folderCount = folderCount
        self.buckets = buckets
        self.directoryBytes = directoryBytes
        self.updated = updated
    }

    /// Bytes stored inside `bucket` (a top-level folder name).
    public func bytes(in bucket: String) -> Int64 {
        buckets[bucket] ?? 0
    }

    /// Bytes stored directly at the root, outside any folder.
    public var rootBytes: Int64 {
        buckets[""] ?? 0
    }

    /// Everything not accounted for by `names`.
    public func bytes(excluding names: Set<String>) -> Int64 {
        let known = names.reduce(Int64(0)) { $0 + bytes(in: $1) }
        return max(0, totalBytes - known)
    }
}
