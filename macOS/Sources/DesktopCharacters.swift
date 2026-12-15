import AppKit
import CoreText
import ImageIO

struct DesktopWallpaper: Equatable {
    let url: URL?
    let modified: Date?
    let usesDarkAppearance: Bool
    let requiresRenderedImage: Bool
    let scaling: NSImageScaling
    let clips: Bool
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    private let isDynamicHEIF: Bool

    @MainActor
    init(screen: NSScreen, previous: Self? = nil) {
        let workspace = NSWorkspace.shared
        let reported = workspace.desktopImageURL(for: screen).flatMap { $0.isFileURL ? $0 : nil }
        let options = workspace.desktopImageOptions(for: screen)
        let placeholder = reported?.lastPathComponent == "DefaultDesktop.heic"
        let replacement = placeholder || reported == nil ? WallpaperImageSelection.localPhoto(for: screen) : nil
        let localURL = replacement ?? reported
        let modification = localURL.flatMap {
            try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }
        if let previous, previous.url == localURL, previous.modified == modification {
            isDynamicHEIF = previous.isDynamicHEIF
        } else {
            isDynamicHEIF = localURL.map(Self.isDynamicHEIF(at:)) ?? false
        }
        let isVideo = localURL.map { ["mov", "mp4", "m4v", "madesktop"].contains($0.pathExtension.lowercased()) } ?? false
        requiresRenderedImage = (placeholder && replacement == nil) || isVideo || isDynamicHEIF
            || (localURL == nil && options?[.fillColor] == nil)
        usesDarkAppearance = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let fallback: CGFloat = usesDarkAppearance ? 0.17 : 0.86
        let color = (options?[.fillColor] as? NSColor)?.usingColorSpace(.sRGB)?.cgColor
            .converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)
        let components = color?.components
        url = localURL
        modified = modification
        scaling = (options?[.imageScaling] as? NSNumber)
            .flatMap { NSImageScaling(rawValue: $0.uintValue) } ?? .scaleProportionallyUpOrDown
        clips = (options?[.allowClipping] as? NSNumber)?.boolValue ?? true
        if let components, components.count >= 3 {
            red = components[0]
            green = components[1]
            blue = components[2]
        } else {
            red = fallback
            green = fallback
            blue = fallback
        }
    }

    init(url: URL?, scaling: NSImageScaling = .scaleProportionallyUpOrDown, clips: Bool = true,
         fill: CGFloat = 0.2, usesDarkAppearance: Bool = false) {
        self.url = url
        self.scaling = scaling
        self.clips = clips
        self.usesDarkAppearance = usesDarkAppearance
        requiresRenderedImage = false
        isDynamicHEIF = false
        modified = nil
        red = fill
        green = fill
        blue = fill
    }

    private static func isDynamicHEIF(at url: URL) -> Bool {
        guard ["heic", "heif", "heics", "heifs"].contains(url.pathExtension.lowercased()),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 1 else { return false }
        let primary = CGImageSourceGetPrimaryImageIndex(source)
        guard let metadata = CGImageSourceCopyMetadataAtIndex(source, primary, nil) else { return true }
        if CGImageMetadataCopyTagWithPath(metadata, nil, "apple_desktop:solar" as CFString) != nil
            || CGImageMetadataCopyTagWithPath(metadata, nil, "apple_desktop:h24" as CFString) != nil {
            return true
        }
        // An appearance-only image can be resolved directly from its light and dark indices.
        return CGImageMetadataCopyTagWithPath(metadata, nil, "apple_desktop:apr" as CFString) == nil
    }
}

private struct WallpaperBrightness {
    private static let linearComponents: [CGFloat] = (0...255).map {
        let component = CGFloat($0) / 255
        if component <= 0.04045 { return component / 12.92 }
        return pow((component + 0.055) / 1.055, 2.4)
    }

    let width: Int
    let height: Int
    let values: [CGFloat]

    init(wallpaper: DesktopWallpaper, displaySize: CGSize, renderedImage: CGImage?) {
        let longest = max(displaySize.width, displaySize.height)
        width = max(1, Int((displaySize.width / longest * 320).rounded()))
        height = max(1, Int((displaySize.height / longest * 320).rounded()))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: 0, space: colorSpace,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: wallpaper.red, green: wallpaper.green, blue: wallpaper.blue, alpha: 1)
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.fill(bounds)

        if let renderedImage {
            context.interpolationQuality = .high
            context.draw(renderedImage, in: bounds)
        } else if let url = wallpaper.url,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let index = Self.imageIndex(source, dark: wallpaper.usesDarkAppearance)
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 760
            ] as CFDictionary
            if let image = CGImageSourceCreateThumbnailAtIndex(source, index, options) {
                let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
                let pixelWidth = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? Double(image.width)
                let pixelHeight = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? Double(image.height)
                let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
                let native = (5...8).contains(orientation)
                    ? CGSize(width: pixelHeight, height: pixelWidth)
                    : CGSize(width: pixelWidth, height: pixelHeight)
                let rect = Self.imageRect(
                    thumbnail: CGSize(width: image.width, height: image.height),
                    originalSize: native, bounds: bounds, display: displaySize, wallpaper: wallpaper
                )
                context.interpolationQuality = .high
                context.draw(image, in: rect)
            }
        }

        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        let rowBytes = context.bytesPerRow
        var mapped: [CGFloat] = []
        mapped.reserveCapacity(width * height)
        for row in 0..<height {
            for column in 0..<width {
                let offset = row * rowBytes + column * 4
                let r = Self.linearComponents[Int(bytes[offset])]
                let g = Self.linearComponents[Int(bytes[offset + 1])]
                let b = Self.linearComponents[Int(bytes[offset + 2])]
                mapped.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
            }
        }
        values = mapped
    }

    func brightness(x: CGFloat, y: CGFloat) -> CGFloat {
        let column = min(max(x * CGFloat(width - 1), 0), CGFloat(width - 1))
        let row = min(max((1 - y) * CGFloat(height - 1), 0), CGFloat(height - 1))
        let left = Int(column)
        let top = Int(row)
        let right = min(left + 1, width - 1)
        let bottom = min(top + 1, height - 1)
        let upper = values[top * width + left] * (1 - column + CGFloat(left))
            + values[top * width + right] * (column - CGFloat(left))
        let lower = values[bottom * width + left] * (1 - column + CGFloat(left))
            + values[bottom * width + right] * (column - CGFloat(left))
        return upper * (1 - row + CGFloat(top)) + lower * (row - CGFloat(top))
    }

    private static func imageIndex(_ source: CGImageSource, dark: Bool) -> Int {
        let primary = CGImageSourceGetPrimaryImageIndex(source)
        let count = CGImageSourceGetCount(source)
        guard count > 1,
              let metadata = CGImageSourceCopyMetadataAtIndex(source, primary, nil),
              let tag = CGImageMetadataCopyTagWithPath(metadata, nil, "apple_desktop:apr" as CFString),
              let encoded = CGImageMetadataTagCopyValue(tag) as? String,
              let data = Data(base64Encoded: encoded),
              let appearance = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                  as? [String: NSNumber],
              let index = appearance[dark ? "d" : "l"]?.intValue,
              index >= 0 && index < count else { return primary }
        return index
    }

    private static func imageRect(thumbnail: CGSize, originalSize: CGSize, bounds: CGRect,
                                  display: CGSize, wallpaper: DesktopWallpaper) -> CGRect {
        if wallpaper.scaling == .scaleAxesIndependently { return bounds }
        let size: CGSize
        if wallpaper.scaling == .scaleNone {
            size = CGSize(width: originalSize.width * bounds.width / display.width,
                          height: originalSize.height * bounds.height / display.height)
        } else {
            let horizontalFit = bounds.width / thumbnail.width
            let verticalFit = bounds.height / thumbnail.height
            var fit = wallpaper.clips ? max(horizontalFit, verticalFit) : min(horizontalFit, verticalFit)
            if wallpaper.scaling == .scaleProportionallyDown {
                let nativeFit = originalSize.width / thumbnail.width * bounds.width / display.width
                fit = min(fit, nativeFit)
            }
            size = CGSize(width: thumbnail.width * fit, height: thumbnail.height * fit)
        }
        return CGRect(x: bounds.midX - size.width * 0.5, y: bounds.midY - size.height * 0.5,
                      width: size.width, height: size.height)
    }
}

/// Each cell is a function of its desktop coordinates alone. Neither the
/// wallpaper, the current fish, nor animation time changes its ASCII value.
enum DesktopCharacters {
    static let columnWidth: CGFloat = 5.5
    static let rowHeight: CGFloat = 8.5
    private static let alphabet = Array("..:::-==++**#%%@/|$02356789ABCDEFHJKMRSUWXY")

    struct Texture {
        let image: CGImage
        fileprivate let frame: CGRect
        fileprivate let scale: CGFloat
        fileprivate let preview: Bool
        fileprivate let lightInk: [Bool]
    }

    private struct CharacterTile {
        let light: CGImage
        let dark: CGImage
    }

    static func character(column: Int, row: Int) -> Character {
        var value = UInt32(truncatingIfNeeded: column) &* 0x9E3779B1
        value ^= UInt32(truncatingIfNeeded: row) &* 0x85EBCA77
        value ^= value >> 16
        value = value &* 0x7FEB352D
        value ^= value >> 15
        value = value &* 0x846CA68B
        value ^= value >> 16
        return alphabet[Int(value % UInt32(alphabet.count))]
    }

    static func makeTexture(frame: CGRect, scale: CGFloat, wallpaper: DesktopWallpaper,
                            renderedImage: CGImage? = nil) -> CGImage? {
        makeTexture(frame: frame, scale: scale, wallpaper: wallpaper, renderedImage: renderedImage,
                    reusing: nil)?.image
    }

    static func makeTexture(frame: CGRect, scale: CGFloat, wallpaper: DesktopWallpaper,
                            renderedImage: CGImage? = nil, reusing previous: Texture?) -> Texture? {
        let size = frame.size
        guard size.width > 0, size.height > 0, scale > 0 else { return nil }
        let map = WallpaperBrightness(wallpaper: wallpaper, displaySize: size, renderedImage: renderedImage)
        let preview = wallpaper.requiresRenderedImage && renderedImage == nil
        let columns = Int(floor(frame.minX / columnWidth))..<Int(ceil(frame.maxX / columnWidth))
        let rows = Int(floor(frame.minY / rowHeight))..<Int(ceil(frame.maxY / rowHeight))
        var lightInk: [Bool] = []
        lightInk.reserveCapacity(rows.count * columns.count)
        for row in rows {
            let y = (CGFloat(row) * rowHeight - frame.minY + rowHeight / 2) / size.height
            for column in columns {
                let x = (CGFloat(column) * columnWidth - frame.minX + columnWidth / 2) / size.width
                // Black and white have equal contrast at relative luminance 0.179.
                lightInk.append(map.brightness(x: x, y: y) < 0.179)
            }
        }
        if let previous, previous.frame == frame, previous.scale == scale, previous.preview == preview,
           previous.lightInk == lightInk {
            return previous
        }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let pixelWidth = Int((size.width * scale).rounded(.up))
        let pixelHeight = Int((size.height * scale).rounded(.up))
        guard let image = bitmap(width: pixelWidth, height: pixelHeight, colorSpace: colorSpace)
        else { return nil }
        image.interpolationQuality = .none
        image.setBlendMode(.copy)

        let font = CTFontCreateWithName("Menlo-Regular" as CFString, 8.1, nil)
        let tileWidth = Int((columnWidth * scale).rounded(.up))
        let tileHeight = Int((rowHeight * scale).rounded(.up))
        var tiles: [Character: CharacterTile] = [:]
        for character in Set(alphabet) {
            var scalar = String(character).utf16.first!
            var glyph = CGGlyph()
            guard CTFontGetGlyphsForCharacters(font, &scalar, &glyph, 1),
                  let path = CTFontCreatePathForGlyph(font, glyph, nil),
                  let light = tile(path, onDark: true, strongerOutline: preview, scale: scale, width: tileWidth,
                                   height: tileHeight, colorSpace: colorSpace),
                  let dark = tile(path, onDark: false, strongerOutline: preview, scale: scale, width: tileWidth,
                                  height: tileHeight, colorSpace: colorSpace) else { continue }
            tiles[character] = CharacterTile(light: light, dark: dark)
        }

        for (rowIndex, row) in rows.enumerated() {
            let y = CGFloat(row) * rowHeight - frame.minY
            let bottom = (y * scale).rounded()
            let top = ((y + rowHeight) * scale).rounded()
            let offset = rowIndex * columns.count
            for (columnIndex, column) in columns.enumerated() {
                let x = CGFloat(column) * columnWidth - frame.minX
                guard let tile = tiles[character(column: column, row: row)] else { continue }
                let left = (x * scale).rounded()
                let right = ((x + columnWidth) * scale).rounded()
                let rect = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
                image.draw(lightInk[offset + columnIndex] ? tile.light : tile.dark, in: rect)
            }
        }
        guard let raster = image.makeImage() else { return nil }
        return Texture(image: raster, frame: frame, scale: scale, preview: preview, lightInk: lightInk)
    }

    private static func tile(_ path: CGPath, onDark: Bool, strongerOutline: Bool, scale: CGFloat, width: Int,
                             height: Int, colorSpace: CGColorSpace) -> CGImage? {
        guard let tile = bitmap(width: width, height: height, colorSpace: colorSpace) else { return nil }
        tile.scaleBy(x: scale, y: scale)
        tile.translateBy(x: columnWidth * 0.05, y: rowHeight * 0.5 - 2.65)
        tile.setLineJoin(.round)
        tile.setLineWidth(strongerOutline ? 0.91 : 0.42)
        if onDark {
            tile.setStrokeColor(red: 0.015, green: 0.037, blue: 0.058, alpha: 0.63)
            tile.setFillColor(gray: 1, alpha: 1)
        } else {
            tile.setStrokeColor(red: 1, green: 1, blue: 1, alpha: 0.61)
            tile.setFillColor(gray: 0.022, alpha: 1)
        }
        tile.addPath(path)
        tile.strokePath()
        tile.addPath(path)
        tile.fillPath()
        return tile.makeImage()
    }

    private static func bitmap(width: Int, height: Int, colorSpace: CGColorSpace) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
}
