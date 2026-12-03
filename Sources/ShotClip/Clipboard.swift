import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Puts images on the pasteboard. PNG files go on as their own bytes (no re-encoding);
/// TIFF, which a few older apps want, is only produced if an app asks for it.
@MainActor
enum Clipboard {
    private static var providers: [ImageProvider] = []

    static func copy(_ urls: [URL]) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        providers = urls.map(ImageProvider.init)
        let items = providers.map { provider -> NSPasteboardItem in
            let item = NSPasteboardItem()
            if provider.url.pathExtension.lowercased() == "png",
               let data = try? Data(contentsOf: provider.url) {
                item.setData(data, forType: .png)
                item.setDataProvider(provider, forTypes: [.tiff])
            } else {
                item.setDataProvider(provider, forTypes: [.png, .tiff])
            }
            return item
        }
        pasteboard.writeObjects(items)
    }
}

final class ImageProvider: NSObject, NSPasteboardItemDataProvider {
    let url: URL
    init(url: URL) { self.url = url }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem,
                    provideDataForType type: NSPasteboard.PasteboardType) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
        let uti = (type == .tiff ? UTType.tiff : UTType.png).identifier as CFString
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, uti, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return }
        item.setData(data as Data, forType: type)
    }
}
