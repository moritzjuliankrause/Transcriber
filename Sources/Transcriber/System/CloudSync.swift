import Foundation

/// Keeps cloud File Providers (OneDrive, iCloud Drive, Dropbox, …) away from files that are
/// still being written. The `com.apple.fileprovider.ignore#P` extended attribute tells the
/// File Provider framework to leave a file alone; removing it lets the finished file sync.
/// Outside a File Provider folder the attribute is harmless.
enum CloudSync {
    private static let ignoreAttribute = "com.apple.fileprovider.ignore#P"

    static func exclude(_ url: URL, _ excluded: Bool) {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return }
            if excluded {
                var one: UInt8 = 0x31   // "1"
                _ = setxattr(path, ignoreAttribute, &one, 1, 0, 0)
            } else {
                _ = removexattr(path, ignoreAttribute, 0)
            }
        }
    }
}
