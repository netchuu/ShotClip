import Foundation

struct Shot: Identifiable, Hashable {
    let url: URL
    let date: Date
    var id: URL { url }
}

/// Lists the screenshot folder and watches it with a kernel vnode source:
/// no polling, no timers, zero CPU while nothing changes.
@MainActor
final class ShotStore: ObservableObject {
    @Published private(set) var shots: [Shot] = []
    let folder: URL
    /// Called with screenshots that just appeared.
    var onNew: (([Shot]) -> Void)?

    private var known: Set<URL> = []
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "gif", "bmp"]

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        shots = scan()
        known = Set(shots.map(\.url))
        watch()
    }

    /// The folder macOS saves screenshots to (`defaults read com.apple.screencapture location`).
    static func systemScreenshotFolder() -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let path = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        }
        return home.appendingPathComponent("Desktop", isDirectory: true)
    }

    func trash(_ shot: Shot) {
        try? FileManager.default.trashItem(at: shot.url, resultingItemURL: nil)
    }

    // MARK: - Scanning

    private func scan() -> [Shot] {
        let keys: Set<URLResourceKey> = [.creationDateKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        ) else { return [] }
        return urls.compactMap { url -> Shot? in
            guard Self.imageExtensions.contains(url.pathExtension.lowercased()),
                  let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true else { return nil }
            return Shot(url: url, date: values.creationDate ?? .distantPast)
        }
        .sorted { $0.date > $1.date }
    }

    private func refresh(notify: Bool) {
        let now = scan()
        let added = now.filter { !known.contains($0.url) }
        known = Set(now.map(\.url))
        shots = now
        // Only fresh files count: something moved in from elsewhere is not a new screenshot.
        let fresh = added.filter { $0.date.timeIntervalSinceNow > -60 }
        if notify, !fresh.isEmpty {
            onNew?(fresh.sorted { $0.url.lastPathComponent < $1.url.lastPathComponent })
        }
    }

    // MARK: - Watching

    private func watch() {
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                MainActor.assumeIsolated { self?.rewatch() }
            }
            return
        }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main
        )
        src.setEventHandler { [weak self, unowned src] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if src.data.contains(.delete) || src.data.contains(.rename) {
                    self.rewatch()
                } else {
                    self.scheduleRefresh()
                }
            }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    /// The folder itself was deleted or moved: recreate it and watch again.
    private func rewatch() {
        source?.cancel()
        source = nil
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        watch()
        refresh(notify: false)
    }

    /// Coalesces bursts, e.g. one file per display for ⌘⇧3.
    private func scheduleRefresh() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.refresh(notify: true) }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
}
