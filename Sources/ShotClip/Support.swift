import AppKit
import Carbon.HIToolbox
import ImageIO
import ServiceManagement

// MARK: - Thumbnails

/// Downsampled thumbnails, decoded off the main thread. Full-size images are never kept.
enum Thumbnails {
    private static let cache: NSCache<NSURL, CGImage> = {
        let cache = NSCache<NSURL, CGImage>()
        cache.countLimit = 60
        return cache
    }()

    static func cached(_ url: URL) -> CGImage? { cache.object(forKey: url as NSURL) }

    static func load(_ url: URL, maxPixels: Int = 280) async -> CGImage? {
        if let hit = cached(url) { return hit }
        let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
            else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }.value
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }
}

// MARK: - Launch at login

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("ShotClip: login item change failed: \(error)")
        }
    }
}

// MARK: - Global hotkey (Carbon: needs no Accessibility permission)

@MainActor
final class HotKey {
    static var action: (() -> Void)?
    private var ref: EventHotKeyRef?

    /// Default: ⌃⌥V
    init(keyCode: Int = kVK_ANSI_V, modifiers: Int = controlKey | optionKey, action: @escaping () -> Void) {
        HotKey.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x5348_4F54), id: 1) // "SHOT"
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref)
    }
}
