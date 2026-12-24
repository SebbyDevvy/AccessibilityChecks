import Foundation

/// The Swift and Kotlin files to check: some folders under a root, minus exclusions.
public struct SourceTree: Sendable {
    public enum Failure: Error, Equatable, CustomStringConvertible {
        case notFound(String)
        case noSwiftFiles(String)

        public var description: String {
            switch self {
            case .notFound(let path): "no such file or folder: \(path)"
            case .noSwiftFiles(let path): "no Swift or Kotlin files to check in \(path)"
            }
        }
    }

    public let root: URL
    public let folders: [String]
    public let exclusions: Set<String>

    /// - Parameters:
    ///   - root: The folder that `folders` and reported paths are relative to.
    ///   - folders: Folders or files to check. Empty means everything in `root`.
    ///   - exclusions: File or folder names to skip wherever they appear.
    ///     Hidden folders, such as `.build`, and folders whose names end in
    ///     "Tests" are always skipped. So are Kotlin files in `build` and test
    ///     folders, such as `src/androidTest`.
    public init(
        root: URL,
        folders: [String] = [],
        excluding exclusions: Set<String> = ["Pods", "Carthage", "DerivedData"]
    ) {
        self.root = root.standardizedFileURL.resolvingSymlinksInPath()
        self.folders = folders
        self.exclusions = exclusions
    }

    /// Every matching file, sorted by path. Throws when a folder is missing or
    /// nothing matches, so a mistyped path can't look like a clean result.
    public func sourceFiles() throws -> [URL] {
        let starts = folders.isEmpty ? [root] : folders.map { root.appending(path: $0) }
        var files: Set<URL> = []
        for start in starts {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: start.path, isDirectory: &isDirectory) else {
                throw Failure.notFound(start.path)
            }
            guard isDirectory.boolValue else {
                files.insert(start)
                continue
            }
            guard let enumerator = FileManager.default.enumerator(
                at: start, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ) else { throw Failure.notFound(start.path) }
            for case let url as URL in enumerator {
                let name = url.lastPathComponent
                if exclusions.contains(name) || name.hasSuffix("Tests") {
                    enumerator.skipDescendants()
                } else if url.pathExtension == "swift" || (url.pathExtension == "kt" && !isGeneratedOrTest(url, under: start)) {
                    files.insert(url)
                }
            }
        }
        guard !files.isEmpty else { throw Failure.noSwiftFiles(root.path) }
        return files.sorted { $0.path < $1.path }
    }

    /// The Swift files from `sourceFiles()`.
    public func swiftFiles() throws -> [URL] {
        let files = try sourceFiles().filter { $0.pathExtension == "swift" }
        guard !files.isEmpty else { throw Failure.noSwiftFiles(root.path) }
        return files
    }

    private func isGeneratedOrTest(_ file: URL, under start: URL) -> Bool {
        file.pathComponents.dropFirst(start.pathComponents.count).dropLast().contains {
            $0 == "build" || $0 == "test" || $0.hasSuffix("Test")
        }
    }

    func relativePath(of file: URL) -> String {
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        let path = file.resolvingSymlinksInPath().path
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
    }
}
