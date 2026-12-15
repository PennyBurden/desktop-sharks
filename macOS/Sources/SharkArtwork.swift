import AppKit
import CoreText
import Darwin
import QuartzCore

/// Rasterizes the character grid once per pose. Desktop windows only move
/// and rotate the cached transparent sprites as the fish swim.
@MainActor
final class SharkArtwork {
    static let frameCount = 18
    static let canvasWidth = 550
    static let canvasHeight = 288
    static let aspect = CGFloat(canvasHeight) / CGFloat(canvasWidth)

    private struct FormKey: Hashable {
        let species: SharkSpecies
        let projection: SharkProjection
    }

    private struct FrameKey: Hashable {
        let form: FormKey
        let phase: Int
    }

    private struct Cell {
        let position: CGPoint
        let character: Character
        let ink: Int
    }

    private let horizontalStep: CGFloat = 0.0294
    private let verticalStep: CGFloat = 0.0435
    private let pixelsPerUnit: CGFloat = 225
    private let characters = Array(".:-=+*#%@/\\oO")
    private var glyphPaths: [Character: CGPath] = [:]
    private var samples: [FormKey: [Cell]] = [:]
    private var frames: [FrameKey: CGImage] = [:]
    private var stencils: [FrameKey: CGImage] = [:]
    private var forms: [FormKey: SharkForm] = [:]

    init() {
        let font = CTFontCreateWithName("Menlo-Regular" as CFString, 10.1, nil)
        for letter in characters {
            var code = String(letter).utf16.first!
            var glyph = CGGlyph()
            guard CTFontGetGlyphsForCharacters(font, &code, &glyph, 1),
                  let path = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
            glyphPaths[letter] = path
        }
    }

    func sprite(for species: SharkSpecies, projection: SharkProjection, phase: Int = 0) -> CGImage {
        let form = FormKey(species: species, projection: projection)
        let frameIndex = projection == .overhead || projection == .profile ? phase % Self.frameCount : 0
        let key = FrameKey(form: form, phase: frameIndex)
        if let image = frames[key] { return image }
        let cells = samples[form] ?? createCells(for: form)
        samples[form] = cells
        let image = makeImage(for: key, cells: cells)
        frames[key] = image
        return image
    }

    func stencil(for species: SharkSpecies, projection: SharkProjection, phase: Int = 0) -> CGImage {
        let formKey = FormKey(species: species, projection: projection)
        let moving = projection == .overhead || projection == .profile
        let key = FrameKey(form: formKey, phase: moving ? phase % Self.frameCount : 0)
        if let cached = stencils[key] { return cached }

        let form = forms[formKey] ?? SharkShapes.form(of: species, projection: projection)
        forms[formKey] = form
        let image = makeStencil(for: key, form: form)
        stencils[key] = image
        return image
    }

    private func makeStencil(for key: FrameKey, form: SharkForm) -> CGImage {
        let size = CGSize(width: 384, height: 201)
        let scale = size.width * pixelsPerUnit / CGFloat(Self.canvasWidth)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: size.width * 0.5, y: size.height * 0.5)
        context.scaleBy(x: scale, y: scale)
        let species = key.form.species
        let projection = key.form.projection
        let phase = CGFloat(key.phase) * 2 * .pi / CGFloat(Self.frameCount)
        let warp: (CGPoint) -> CGPoint = {
            Self.flex($0, species: species, projection: projection, phase: phase)
        }
        let body = warpedPath(form.body, by: warp)
        let fins = form.fins.map { warpedPath($0, by: warp) }
        let isTop = projection == .overhead

        func illuminate(_ path: CGPath, with alpha: [CGFloat], lower: CGFloat, upper: CGFloat) {
            context.saveGState()
            context.addPath(path)
            context.clip()
            let shades = alpha.map { CGColor(gray: 1, alpha: $0) } as CFArray
            let gradient = CGGradient(colorsSpace: colorSpace, colors: shades, locations: [0, 0.51, 1])!
            context.setBlendMode(.copy)
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: lower),
                                       end: CGPoint(x: 0, y: upper),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }

        for fin in fins {
            illuminate(fin, with: [0.55, 0.88, 0.62], lower: -0.42, upper: 0.52)
        }
        let trunkTones: [CGFloat]
        if isTop {
            trunkTones = species == .whale ? [0.54, 0.76, 0.65] : [0.72, 0.98, 0.80]
        } else {
            trunkTones = species == .whale ? [0.94, 0.73, 0.57] : [0.97, 0.90, 0.63]
        }
        illuminate(body, with: trunkTones, lower: -0.28, upper: 0.28)

        context.saveGState()
        context.addPath(body)
        context.clip()
        context.setBlendMode(.copy)
        context.setLineCap(.round)
        if species == .whale && (isTop || projection == .profile) {
            // The spotted pattern changes visibility, not the characters in a cell.
            for row in -4...4 {
                for column in -6...8 {
                    let x = CGFloat(column) * 0.106 + (row.isMultiple(of: 2) ? 0.047 : 0)
                    let y = CGFloat(row) * 0.052
                    guard isTop || y > -0.15 else { continue }
                    let point = warp(CGPoint(x: x, y: y))
                    let radius = (row + column).isMultiple(of: 4) ? 0.024 : 0.017
                    context.setFillColor(gray: 1, alpha: 1)
                    context.fillEllipse(in: CGRect(x: point.x - radius, y: point.y - radius,
                                                   width: radius * 2, height: radius * 2))
                }
            }
        }
        if let gills = form.gills {
            context.setStrokeColor(gray: 1, alpha: 0.21)
            context.setLineWidth(0.010)
            for index in 0..<5 {
                let x = gills.lowerBound + (gills.upperBound - gills.lowerBound) * CGFloat(index) / 4
                let height = gillRow(for: species)
                if isTop {
                    for sign: CGFloat in [-1, 1] {
                        context.move(to: warp(CGPoint(x: x + 0.012, y: sign * (height + 0.019))))
                        context.addLine(to: warp(CGPoint(x: x - 0.014, y: sign * (height - 0.029))))
                        context.strokePath()
                    }
                } else {
                    context.move(to: warp(CGPoint(x: x + 0.006, y: 0.025)))
                    context.addQuadCurve(to: warp(CGPoint(x: x - 0.007, y: -0.091)),
                                         control: warp(CGPoint(x: x - 0.011, y: -0.037)))
                    context.strokePath()
                }
            }
        }
        for eye in form.eyes {
            let point = warp(eye)
            context.setFillColor(gray: 1, alpha: 0.98)
            context.fillEllipse(in: CGRect(x: point.x - 0.027, y: point.y - 0.023, width: 0.054, height: 0.046))
            context.setFillColor(gray: 1, alpha: 0.17)
            context.fillEllipse(in: CGRect(x: point.x - 0.015, y: point.y - 0.012, width: 0.030, height: 0.024))
        }
        context.restoreGState()
        return context.makeImage()!
    }

    private func warpedPath(_ original: CGPath, by warp: (CGPoint) -> CGPoint) -> CGPath {
        let result = CGMutablePath()
        original.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint:
                result.move(to: warp(element.points[0]))
            case .addLineToPoint:
                result.addLine(to: warp(element.points[0]))
            case .addQuadCurveToPoint:
                result.addQuadCurve(to: warp(element.points[1]), control: warp(element.points[0]))
            case .addCurveToPoint:
                result.addCurve(to: warp(element.points[2]), control1: warp(element.points[0]),
                                control2: warp(element.points[1]))
            case .closeSubpath:
                result.closeSubpath()
            @unknown default:
                break
            }
        }
        return result
    }

    private func createCells(for key: FormKey) -> [Cell] {
        let species = key.species
        let projection = key.projection
        let outline = SharkShapes.form(of: species, projection: projection)
        let bodyBounds = outline.body.boundingBoxOfPath
        let finBounds = outline.fins.map(\.boundingBoxOfPath)
        let isTop = projection == .overhead
        let isEnd = projection == .approaching || projection == .receding
        let inkRamp = Array(":-=+*#%@")

        func region(at point: CGPoint) -> Int {
            if bodyBounds.contains(point) && outline.body.contains(point) { return 2 }
            for (index, fin) in outline.fins.enumerated()
            where finBounds[index].contains(point) && fin.contains(point) {
                return 1
            }
            return 0
        }

        // Snap eye centers to the character grid so they stay legible when small.
        let eyes = outline.eyes.map { eye in
            CGPoint(x: (eye.x / horizontalStep).rounded() * horizontalStep,
                    y: (eye.y / verticalStep).rounded() * verticalStep)
        }
        let edgeOffsets = [
            CGPoint(x: horizontalStep * 0.79, y: 0), CGPoint(x: -horizontalStep * 0.79, y: 0),
            CGPoint(x: 0, y: verticalStep * 0.66), CGPoint(x: 0, y: -verticalStep * 0.66)
        ]

        var cells: [Cell] = []
        for row in -14...14 {
            for column in -39...37 {
                let position = CGPoint(x: CGFloat(column) * horizontalStep, y: CGFloat(row) * verticalStep)
                let area = region(at: position)
                guard area > 0 else { continue }

                let isEye = eyes.contains { abs($0.x - position.x) < 0.004 && abs($0.y - position.y) < 0.004 }
                if isEye {
                    cells.append(Cell(position: position, character: "o", ink: 7))
                    continue
                }

                let edge = edgeOffsets.contains {
                    region(at: CGPoint(x: position.x + $0.x, y: position.y + $0.y)) == 0
                }
                let noise = grain(column: column, row: row)
                let x = position.x
                let y = position.y
                let flank = isTop ? abs(y) : -y

                if let gills = outline.gills, area == 2, gills.contains(x), abs(column) % 2 == 0 {
                    let gillLine = isTop
                        ? abs(flank - gillRow(for: species)) < verticalStep * 0.60
                        : abs(y + 0.029 + (0.55 - x) * 0.21) < verticalStep * 0.85
                    if gillLine {
                        let slit: Character = isTop && y < 0 ? "\\" : "/"
                        cells.append(Cell(position: position, character: slit, ink: 1))
                        continue
                    }
                }

                if species == .whale && area == 2 && x > -0.72 && (isTop || isEnd || y > -0.095) {
                    let columnOffset = abs(row) % 4 > 1 ? 2 : 0
                    let dot = (column + columnOffset + 45) % 5 == 0 && abs(row) % 2 == 0
                    if dot {
                        cells.append(Cell(position: position, character: "@", ink: 7))
                        continue
                    }
                }

                let flankLight = isTop
                    ? min(1, flank / 0.30) * 0.16 + y * 0.31
                    : min(max(0.5 + flank * 2.2, 0), 1) * 0.37
                let ridge = isTop && area == 2 && abs(y + x * 0.018) < 0.028 && (-0.29...0.37).contains(x)
                let base = species == .whale ? 0.40 : 0.57
                let silhouetteRim = edge ? (y >= 0 || isTop ? 0.12 : 0.09) : 0.0
                let brightness = min(max(base + flankLight + silhouetteRim
                    + (ridge ? 0.13 : 0.0) + (area == 1 ? -0.055 : 0)
                    + (noise - 0.5) * 0.27, 0), 1)

                let ink = min(6, max(2, Int((brightness * 6).rounded())))
                let density = min(7, max(0, Int(((brightness + (noise - 0.5) * 0.26) * 7).rounded())))
                let shape: Character
                if edge && noise < 0.26 {
                    shape = noise < 0.11 ? "." : ":"
                } else {
                    shape = inkRamp[density]
                }
                cells.append(Cell(position: position, character: shape, ink: ink))
            }
        }
        return cells
    }

    private func makeImage(for key: FrameKey, cells: [Cell]) -> CGImage {
        let context = CGContext(
            data: nil, width: Self.canvasWidth, height: Self.canvasHeight,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!

        let species = key.form.species
        let projection = key.form.projection
        let phase = CGFloat(key.phase) * 2 * .pi / CGFloat(Self.frameCount)
        let paths = (0..<8).map { _ in CGMutablePath() }
        let silhouette = CGMutablePath()
        let halfWidth = CGFloat(Self.canvasWidth) * 0.5
        let halfHeight = CGFloat(Self.canvasHeight) * 0.5

        for cell in cells {
            guard let glyph = glyphPaths[cell.character] else { continue }
            let point = Self.flex(cell.position, species: species, projection: projection, phase: phase)
            let x = halfWidth + point.x * pixelsPerUnit - 2.98
            let y = halfHeight + point.y * pixelsPerUnit - 3.12
            let transform = CGAffineTransform(translationX: x, y: y)
            paths[cell.ink].addPath(glyph, transform: transform)
            silhouette.addPath(glyph, transform: transform)
        }

        // Ink shadows retain legibility on bright or patterned wallpapers.
        context.setShadow(offset: CGSize(width: 0, height: -0.35), blur: 1.9,
                          color: CGColor(red: 0.018, green: 0.055, blue: 0.087, alpha: 0.95))
        context.setFillColor(CGColor(red: 0.025, green: 0.080, blue: 0.112, alpha: 0.87))
        context.addPath(silhouette)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0)
        context.setStrokeColor(CGColor(red: 0.022, green: 0.071, blue: 0.105, alpha: 0.83))
        context.setLineWidth(1.25)
        context.addPath(silhouette)
        context.strokePath()

        let colors = palette(for: species)
        for (index, path) in paths.enumerated() {
            let color = colors[index]
            context.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: color.3)
            context.addPath(path)
            context.fillPath()
        }
        return context.makeImage()!
    }

    static func flex(_ point: CGPoint, species: SharkSpecies, projection: SharkProjection, phase: CGFloat) -> CGPoint {
        guard projection == .overhead || projection == .profile else { return point }
        let amplitude = species.swimming.tailFlex * (projection == .overhead ? 1 : 0.26)
        let start = species == .thresher ? 0.71 : 0.62
        let length = species == .thresher ? 1.87 : 1.73
        let x = Double(point.x)
        let y = Double(point.y)
        let t = min(max((start - x) / length, 0), 1)
        let wave = Double(phase) - 4.35 * t
        let strength = t * t * (0.49 + 0.51 * t)
        let sway = Darwin.sin(wave)
        let displacement = amplitude * strength * sway
        let slope = amplitude * (4.35 * strength * Darwin.cos(wave) - (0.98 * t + 1.53 * t * t) * sway) / length
        let rotation = Darwin.atan(slope) * (projection == .overhead ? 0.66 : 0.38)
        return CGPoint(x: x - Darwin.sin(rotation) * y,
                       y: displacement + Darwin.cos(rotation) * y)
    }

    private func gillRow(for species: SharkSpecies) -> CGFloat {
        switch species {
        case .hammerhead: 0.107
        case .white: 0.179
        case .whale: 0.206
        case .thresher: 0.139
        }
    }

    private func grain(column: Int, row: Int) -> CGFloat {
        var value = UInt32(truncatingIfNeeded: column &* 198491317 ^ row &* 6542989)
        value ^= value >> 17
        value = value &* 0xED5AD4BB
        value ^= value >> 11
        return CGFloat(value & 1023) / 1023
    }

    private func palette(for species: SharkSpecies) -> [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        let warm: CGFloat = species == .whale ? 0.035 : 0
        let cool: CGFloat = species == .thresher ? 0.050 : 0
        let mint: CGFloat = species == .hammerhead ? 0.018 : 0
        return [
            (0.14, 0.29, 0.41, 0.85), (0.22, 0.41, 0.53, 0.94),
            (0.34 + warm, 0.53 + mint, 0.65 + cool, 0.94),
            (0.45 + warm, 0.65 + mint, 0.76 + cool, 0.96),
            (0.59 + warm, 0.76 + mint, 0.85 + cool, 0.97),
            (0.72 + warm, 0.86 + mint, 0.92 + cool, 0.98),
            (0.85 + warm, 0.93 + mint, 0.99, 1),
            (0.98, 1, 1, 1)
        ]
    }

    static func statusImage() -> NSImage {
        let form = SharkShapes.form(of: .hammerhead, projection: .overhead)
        let icon = NSImage(size: NSSize(width: 23, height: 18), flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.translateBy(x: bounds.midX, y: bounds.midY)
            context.rotate(by: 0.47)
            context.scaleBy(x: 8.8, y: 8.8)
            context.setFillColor(NSColor.black.cgColor)
            context.addPath(form.body)
            context.fillPath()
            for fin in form.fins {
                context.addPath(fin)
                context.fillPath()
            }
            return true
        }
        icon.isTemplate = true
        return icon
    }
}
