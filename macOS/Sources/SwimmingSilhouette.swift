import QuartzCore

/// A moving vector stencil sampled at the display's cadence. Only this shape
/// moves; the character texture is sampled at fixed desktop coordinates.
@MainActor
final class SwimmingSilhouette {
    let layer = CALayer()
    private let fins = CAShapeLayer()
    private let torso = CAGradientLayer()
    private let torsoClip = CAShapeLayer()
    private let markings = CAShapeLayer()
    private let species: SharkSpecies
    private let overhead: SharkForm
    private let profile: SharkForm
    private let topSpots: [CGPoint]
    private let sideSpots: [CGPoint]
    private var current: SharkProjection?

    init(species: SharkSpecies) {
        self.species = species
        overhead = SharkShapes.form(of: species, projection: .overhead)
        profile = SharkShapes.form(of: species, projection: .profile)
        topSpots = Self.spots(for: species, in: overhead, fromAbove: true)
        sideSpots = Self.spots(for: species, in: profile, fromAbove: false)
        let canvas = CGRect(x: 0, y: 0, width: SharkArtwork.canvasWidth, height: SharkArtwork.canvasHeight)
        layer.bounds = canvas
        fins.fillColor = CGColor(gray: 1, alpha: 0.68)
        torsoClip.fillColor = CGColor(gray: 1, alpha: 1)
        torsoClip.fillRule = .evenOdd
        torso.startPoint = CGPoint(x: 0.5, y: 0.16)
        torso.endPoint = CGPoint(x: 0.5, y: 0.85)
        torso.locations = [0, 0.5, 1]
        markings.fillColor = CGColor(gray: 1, alpha: 0.93)
        for part in [fins, torso, torsoClip, markings] {
            part.frame = canvas
        }
        torso.mask = torsoClip
        for part in [fins, torso, markings] { layer.addSublayer(part) }
    }

    func update(projection: SharkProjection, phase: Double) {
        let isTop = projection == .overhead
        let form = isTop ? overhead : profile
        if current != projection {
            let alpha: [CGFloat]
            if species == .whale {
                alpha = isTop ? [0.44, 0.66, 0.51] : [0.83, 0.67, 0.47]
            } else {
                alpha = isTop ? [0.72, 0.99, 0.84] : [0.98, 0.91, 0.62]
            }
            torso.colors = alpha.map { CGColor(gray: 1, alpha: $0) }
            current = projection
        }
        let radians = phase * 2 * .pi
        let transform: (CGPoint) -> CGPoint = { [species] point in
            let moved = SharkArtwork.flex(point, species: species, projection: projection, phase: radians)
            return CGPoint(x: moved.x * 225 + CGFloat(SharkArtwork.canvasWidth) * 0.5,
                           y: moved.y * 225 + CGFloat(SharkArtwork.canvasHeight) * 0.5)
        }
        let finOutline = CGMutablePath()
        for fin in form.fins { Self.append(fin, to: finOutline, applying: transform) }
        fins.path = finOutline
        let body = CGMutablePath()
        Self.append(form.body, to: body, applying: transform)
        for eye in form.eyes {
            let center = transform(eye)
            body.addEllipse(in: CGRect(x: center.x - 3.4, y: center.y - 2.6, width: 6.8, height: 5.2))
        }
        torsoClip.path = body
        if species == .whale {
            let dots = CGMutablePath()
            for spot in isTop ? topSpots : sideSpots {
                let center = transform(spot)
                dots.addEllipse(in: CGRect(x: center.x - 4.3, y: center.y - 3.7, width: 8.6, height: 7.4))
            }
            markings.path = dots
        }
    }

    private static func spots(for species: SharkSpecies, in form: SharkForm, fromAbove: Bool) -> [CGPoint] {
        guard species == .whale else { return [] }
        var spots: [CGPoint] = []
        let rows = fromAbove ? -4...4 : -2...4
        for row in rows {
            for column in -5...8 {
                let x = CGFloat(column) * 0.107 + (row.isMultiple(of: 2) ? 0.048 : 0)
                let y = CGFloat(row) * 0.052
                let point = CGPoint(x: x, y: y)
                if form.body.contains(point) && form.body.contains(CGPoint(x: x, y: y + 0.025))
                    && form.body.contains(CGPoint(x: x, y: y - 0.025)) {
                    spots.append(point)
                }
            }
        }
        return spots
    }

    private static func append(_ original: CGPath, to path: CGMutablePath, applying transform: (CGPoint) -> CGPoint) {
        original.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint: path.move(to: transform(element.points[0]))
            case .addLineToPoint: path.addLine(to: transform(element.points[0]))
            case .addQuadCurveToPoint:
                path.addQuadCurve(to: transform(element.points[1]), control: transform(element.points[0]))
            case .addCurveToPoint:
                path.addCurve(to: transform(element.points[2]), control1: transform(element.points[0]),
                              control2: transform(element.points[1]))
            case .closeSubpath: path.closeSubpath()
            @unknown default: break
            }
        }
    }
}
