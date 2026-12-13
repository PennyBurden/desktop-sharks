import QuartzCore

@MainActor
final class SharkSprite {
    let layer = CALayer()
    private let stencil = CALayer()
    private let shape: SwimmingSilhouette
    private let turning = CALayer()
    private let species: SharkSpecies
    private var lastTurn: SharkProjection?
    private var previousCrop = CGRect.null
    private var previousDisplay = CGSize.zero

    init(species: SharkSpecies) {
        self.species = species
        shape = SwimmingSilhouette(species: species)
        layer.mask = stencil
        layer.contentsGravity = .resize
        layer.masksToBounds = true
        stencil.addSublayer(shape.layer)
        stencil.addSublayer(turning)
        turning.contentsGravity = .resizeAspect
        turning.isHidden = true
    }

    func updateField(_ image: CGImage?) {
        layer.contents = image
    }

    func render(_ shark: SwimmingShark, viewpoint: SharkViewpoint, size: CGSize,
                scale: CGFloat, artwork: SharkArtwork) {
        let length = shark.length(on: size)
        let x = shark.position.x
        let y = shark.position.y
        let radius = length * 0.548
        let left = floor((x - radius) * scale) / scale
        let bottom = floor((y - radius) * scale) / scale
        let right = ceil((x + radius) * scale) / scale
        let top = ceil((y + radius) * scale) / scale
        let crop = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
            .intersection(CGRect(origin: .zero, size: size))
        if crop.isEmpty || crop.isNull {
            layer.isHidden = true
            return
        }
        layer.isHidden = false
        if crop != previousCrop || size != previousDisplay {
            previousCrop = crop
            previousDisplay = size
            layer.frame = crop
            layer.contentsRect = CGRect(x: crop.minX / size.width, y: crop.minY / size.height,
                                        width: crop.width / size.width, height: crop.height / size.height)
            stencil.frame = CGRect(origin: .zero, size: crop.size)
        }
        layer.zPosition = 1 - shark.depth
        layer.opacity = Float(1 - shark.depth * 0.245)

        let center = CGPoint(x: x - crop.minX, y: y - crop.minY)
        let ratio = length / CGFloat(SharkArtwork.canvasWidth)
        shape.layer.position = center
        turning.isHidden = true
        if viewpoint == .overhead {
            shape.layer.isHidden = false
            shape.layer.opacity = 1
            shape.update(projection: .overhead, phase: shark.phase)
            shape.layer.setAffineTransform(
                CGAffineTransform(rotationAngle: shark.heading).scaledBy(x: ratio, y: ratio)
            )
            return
        }

        // Look across the swimming plane. When crossing the viewing axis,
        // the outline passes through a front or tail view before reversing.
        let horizontal = cos(shark.heading)
        let vertical = sin(shark.heading)
        let reach = abs(horizontal)
        let progress = min(max((reach - 0.10) / 0.58, 0), 1)
        let sideVisibility = progress * progress * (3 - 2 * progress)
        let facing = horizontal < 0 ? -1.0 : 1.0
        let bank = vertical * 0.19
        shape.layer.isHidden = sideVisibility == 0
        if sideVisibility > 0 {
            shape.update(projection: .profile, phase: shark.phase)
            shape.layer.opacity = Float(sideVisibility)
            shape.layer.setAffineTransform(CGAffineTransform(rotationAngle: bank * facing)
                .scaledBy(x: (0.44 + 0.56 * reach) * ratio * facing, y: ratio))
        }
        if sideVisibility < 1 {
            let end: SharkProjection = vertical > 0 ? .receding : .approaching
            if lastTurn != end {
                turning.contents = artwork.stencil(for: species, projection: end)
                lastTurn = end
            }
            turning.isHidden = false
            turning.position = center
            turning.bounds = CGRect(x: 0, y: 0, width: length, height: length * SharkArtwork.aspect)
            turning.opacity = Float(1 - sideVisibility)
            turning.setAffineTransform(CGAffineTransform(rotationAngle: bank * 0.51))
        }
    }
}
