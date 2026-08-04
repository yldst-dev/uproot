import Foundation

struct FileSystemProtectionProbe: SystemProtectionProbe {
    func isRestricted(_ path: String) -> Bool {
        DiskMetrics.isSIPRestricted(path)
    }
}

enum DiskMetrics {
    private static let walkKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey,
        .fileAllocatedSizeKey, .fileSizeKey, .contentAccessDateKey, .contentModificationDateKey,
    ]

    static func exists(_ path: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: path)) != nil
    }

    static func isSIPRestricted(_ path: String) -> Bool {
        var status = stat()
        guard stat(path, &status) == 0 else { return true }
        return status.st_flags & UInt32(bitPattern: SF_RESTRICTED) != 0
    }

    static func isDirectory(_ path: String) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return attributes?[.type] as? FileAttributeType == .typeDirectory
    }

    static func createdAt(_ path: String) -> Date? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else {
            return nil
        }
        return attributes[.creationDate] as? Date ?? attributes[.modificationDate] as? Date
    }

    static func size(_ path: String) -> (size: Int64, isDir: Bool, exists: Bool) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else {
            return (0, false, false)
        }
        guard attributes[.type] as? FileAttributeType == .typeDirectory else {
            return (allocatedSize(ofFile: path, attributes: attributes), false, true)
        }
        return (walk(path).size, true, true)
    }

    static func measure(_ path: String) -> (size: Int64, isDir: Bool, lastAccess: Date?) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else {
            return (0, false, nil)
        }
        let own = accessTime(path: path, attributes: attributes)
        guard attributes[.type] as? FileAttributeType == .typeDirectory else {
            return (allocatedSize(ofFile: path, attributes: attributes), false, own)
        }
        let walked = walk(path)
        var newest = own
        if let seen = walked.lastAccess, newest == nil || seen > newest! {
            newest = seen
        }
        return (walked.size, true, newest)
    }

    private static func walk(_ path: String) -> (size: Int64, lastAccess: Date?) {
        let url = URL(fileURLWithPath: path)
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: Array(walkKeys),
            options: [.producesRelativePathURLs],
            errorHandler: { _, _ in true }
        ) else {
            return (0, nil)
        }

        var total: Int64 = 0
        var newest: Date?
        for case let child as URL in enumerator {
            guard let values = try? child.resourceValues(forKeys: walkKeys) else { continue }
            if values.isSymbolicLink == true { continue }
            if values.isDirectory != true {
                total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
            }
            let modified = values.contentModificationDate
            let accessed = values.contentAccessDate
            var seen = modified
            if let accessed, let modified, accessed > modified {
                seen = accessed
            }
            if let seen, newest == nil || seen > newest! {
                newest = seen
            }
        }
        return (total, newest)
    }

    private static func allocatedSize(ofFile path: String, attributes: [FileAttributeKey: Any]) -> Int64 {
        if attributes[.type] as? FileAttributeType == .typeSymbolicLink {
            return (attributes[.size] as? Int64) ?? 0
        }
        let url = URL(fileURLWithPath: path)
        if let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]),
           let allocated = values.totalFileAllocatedSize ?? values.fileAllocatedSize {
            return Int64(allocated)
        }
        return (attributes[.size] as? Int64) ?? 0
    }

    private static func accessTime(path: String, attributes: [FileAttributeKey: Any]) -> Date? {
        let modified = attributes[.modificationDate] as? Date
        let url = URL(fileURLWithPath: path)
        if let values = try? url.resourceValues(forKeys: [.contentAccessDateKey]),
           let accessed = values.contentAccessDate {
            if let modified, accessed > modified {
                return accessed
            }
            return modified ?? accessed
        }
        return modified
    }
}
