import Combine
import Foundation
import SwiftUI

@MainActor
public final class CacheManager: ObservableObject {
    public static let shared = CacheManager()

    @Published public private(set) var formattedCacheSize: String = "0 KB"
    @Published public private(set) var isCalculating: Bool = false

    private init() {}

    private var calculateGeneration = 0
    private var hasCalculated = false

    public func calculateCacheSize() async {
        // Once per launch is enough for a settings row; recalculating on
        // every appearance kept a spinner (and the run loop) busy while
        // the page scrolled.
        guard !hasCalculated else { return }
        hasCalculated = true
        calculateGeneration += 1
        let generation = calculateGeneration
        isCalculating = true

        let sizeInBytes = await Task.detached(priority: .utility) { () -> Int64 in
            var totalBytes: Int64 = 0
            let fm = FileManager.default

            totalBytes += Int64(URLCache.shared.currentDiskUsage)
            totalBytes += Int64(URLCache.shared.currentMemoryUsage)

            if let cachesDir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
                totalBytes += CacheManager.directorySize(at: cachesDir)
            }

            // Not the temporary directory: it holds in-flight exports and
            // can be huge in the simulator, which made this enumeration
            // drag on while the settings page was scrolling.

            return totalBytes
        }.value

        guard generation == calculateGeneration else { return }
        self.formattedCacheSize = CacheManager.formatBytes(sizeInBytes)
        self.isCalculating = false
    }

    public func clearAllCaches() async {
        URLCache.shared.removeAllCachedResponses()
        // The temporary directory also holds in-flight exports/shares; wiping
        // it wholesale breaks those. Only the caches this app owns are cleared.
        await SWRCacheStore.shared.clearAll()

        NotificationCenter.default.post(name: .localCachePurged, object: nil)
        // Report the real remaining size instead of claiming zero.
        hasCalculated = false
        await calculateCacheSize()
    }

    // MARK: - Private Helpers

    public nonisolated static func directorySize(at directory: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var totalSize: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let resourceValues = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]),
                  let isDir = resourceValues.isDirectory, !isDir,
                  let size = resourceValues.fileSize else { continue }
            totalSize += Int64(size)
        }
        return totalSize
    }

    public nonisolated static func formatBytes(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 KB" }
        return ByteCountFormatters.format(bytes)
    }
}
