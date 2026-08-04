import Foundation

enum Globber {
    private static let metaCharacters: Set<Character> = ["*", "?", "[", "\\"]

    static func hasMeta(_ pattern: String) -> Bool {
        pattern.contains { metaCharacters.contains($0) }
    }

    static func escape(_ value: String) -> String {
        var out = ""
        for character in value {
            if metaCharacters.contains(character) {
                out.append("\\")
            }
            out.append(character)
        }
        return out
    }

    static func match(_ pattern: String, _ name: String) -> Bool {
        pattern.withCString { p in
            name.withCString { n in
                fnmatch(p, n, 0) == 0
            }
        }
    }

    static func glob(_ pattern: String) -> [String] {
        guard hasMeta(pattern) else {
            return DiskMetrics.exists(pattern) ? [PathPolicy.lexicallyClean(pattern)] : []
        }
        let (dir, file) = split(pattern)
        guard hasMeta(dir) else {
            return matches(in: dir, filePattern: file)
        }
        var out: [String] = []
        for candidate in glob(dir) {
            out.append(contentsOf: matches(in: candidate, filePattern: file))
        }
        return out
    }

    private static func split(_ pattern: String) -> (dir: String, file: String) {
        guard let index = pattern.lastIndex(of: "/") else {
            return (".", pattern)
        }
        let file = String(pattern[pattern.index(after: index)...])
        var dir = String(pattern[..<index])
        if dir.isEmpty { dir = "/" }
        return (dir, file)
    }

    private static func matches(in dir: String, filePattern: String) -> [String] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else {
            return []
        }
        let prefix = dir == "/" ? "/" : dir + "/"
        return names.sorted().filter { match(filePattern, $0) }.map { prefix + $0 }
    }
}
