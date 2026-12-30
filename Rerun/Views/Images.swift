import CoreImage.CIFilterBuiltins
import ImageIO
import SwiftUI

/// Fills its frame with a remote image. AsyncImage tends to give up when a lazy grid
/// recycles a cell mid-download, so this loads and caches images itself.
struct RemoteImage: View {
    let url: URL?
    var maxPixels = 900

    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.08))
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: url) {
                guard let url else {
                    image = nil
                    return
                }
                let loaded = await ImageStore.image(at: url, maxPixels: maxPixels)
                if Task.isCancelled { return }
                withAnimation(.easeOut(duration: 0.25)) { image = loaded }
            }
    }
}

struct Avatar: View {
    let channel: Channel
    let size: CGFloat

    var body: some View {
        RemoteImage(url: channel.avatarURL, maxPixels: 300)
            .frame(width: size, height: size)
            .clipShape(Circle())
    }
}

enum ImageStore {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 150
        return cache
    }()

    #if DEBUG
    static func forgetAll() {
        cache.removeAllObjects()
        URLCache.shared.removeAllCachedResponses()
    }
    #endif

    static func image(at url: URL, maxPixels: Int) async -> UIImage? {
        let key = "\(maxPixels) \(url.absoluteString)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = downsample(data, maxPixels: maxPixels) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    /// Cuts one still out of a storyboard sheet.
    static func still(_ frame: Storyboard.Frame) async -> UIImage? {
        guard let sheet = await image(at: frame.sheetURL, maxPixels: 4096)?.cgImage,
              let still = sheet.cropping(to: frame.area) else { return nil }
        return UIImage(cgImage: still)
    }

    private static func downsample(_ data: Data, maxPixels: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }
}

struct QRCode: View {
    let url: URL

    var body: some View {
        if let image = render() {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(28)
                .background(.white, in: .rect(cornerRadius: 32))
                .accessibilityLabel("QR code for \(url.absoluteString)")
        } else {
            Text(url.absoluteString)
        }
    }

    private func render() -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
