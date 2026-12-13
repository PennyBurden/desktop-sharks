import CoreGraphics
import simd

struct SwimmingShark {
    let id: Int
    let species: SharkSpecies
    let sizeVariation: Double
    let restingDepth: Double
    let depthPhase: Double

    var position: SIMD2<Double>
    var heading: Double
    var wanderedHeading: Double
    var nextWander: Double
    var speed: Double
    var phase: Double
    var depth: Double
    var alarm: Double = 0
    var sizeMultiplier: Double = 1
    var turnRate: Double = 0
    var escapeHeading: Double = 0
    var escapeEnds: Double = 0
    var nextStartle: Double = 0
    var nearCursor = false

    func length(on display: CGSize) -> Double {
        let nominal = min(max(min(Double(display.width) * 0.222, Double(display.height) * 0.38), 133), 375)
        return nominal * species.swimming.length * sizeVariation * (1.15 - 0.62 * depth) * sizeMultiplier
    }
}

/// The same fish keep their positions, identity and animation phase across views.
final class SchoolMotion {
    private struct Chase {
        let follower: Int
        let leader: Int
        let until: Double
    }

    private(set) var fish: [SwimmingShark] = []
    private(set) var size: CGSize
    private var identifier = 0
    private var elapsed = 0.0
    private var nextChase = 11.0
    private var chase: Chase?
    private var reactsToCursor = true

    init(size: CGSize) {
        self.size = size
    }

    func setSize(_ newSize: CGSize) {
        guard newSize != size, size.width > 0, size.height > 0 else { return }
        let scale = SIMD2<Double>(newSize.width / size.width, newSize.height / size.height)
        for index in fish.indices {
            fish[index].position *= scale
        }
        size = newSize
    }

    func apply(_ configuration: SchoolConfiguration, initial: Bool = false) {
        reactsToCursor = configuration.reactsToCursor
        for species in SharkSpecies.allCases {
            let existing = fish.filter { $0.species == species }.count
            let desired = configuration[species]
            if desired > existing {
                for index in existing..<desired {
                    fish.append(spawn(species, featured: initial && index == 0))
                }
            } else if desired < existing {
                for _ in desired..<existing {
                    if let index = fish.lastIndex(where: { $0.species == species }) {
                        fish.remove(at: index)
                    }
                }
            }
        }
        for index in fish.indices {
            let species = fish[index].species
            fish[index].sizeMultiplier = Double(configuration.sizePercent(for: species)) / 100
            if !reactsToCursor {
                fish[index].escapeEnds = 0
                fish[index].alarm = 0
                fish[index].nearCursor = false
            }
        }
        if let current = chase,
           !fish.contains(where: { $0.id == current.follower }) || !fish.contains(where: { $0.id == current.leader }) {
            chase = nil
        }
    }

    func advance(seconds step: Double, pointer: CGPoint?) {
        guard !fish.isEmpty, size.width > 0, size.height > 0, step > 0 else { return }
        let dt = min(step, 0.07)
        elapsed += dt
        updateChase()

        let width = Double(size.width)
        let height = Double(size.height)
        let cruise = min(max(height * 0.057, 31), 73)
        let positions = fish.map(\.position)
        let lengths = fish.map { $0.length(on: size) }
        let predictions = fish.map { $0.position + direction($0.heading) * $0.speed * 0.46 }
        let targetIndex = chase.flatMap { selected in fish.firstIndex { $0.id == selected.leader } }
        let cursor = reactsToCursor ? pointer.map { SIMD2<Double>($0.x, $0.y) } : nil

        for index in fish.indices {
            var shark = fish[index]
            let style = shark.species.swimming
            let position = positions[index]
            let heading = direction(shark.heading)
            let length = lengths[index]

            if elapsed > shark.nextWander {
                shark.wanderedHeading = shark.heading + Double.random(in: -0.63...0.63)
                shark.nextWander = elapsed + Double.random(in: 2.8...7.6)
            }
            var course = direction(shark.wanderedHeading) * 0.77 + heading * 0.52
            let inset = min(max(length * 0.39 + cruise * 0.73, 55), min(width, height) * 0.22)
            let projectedPosition = predictions[index]
            let edgeForce = SIMD2(
                edgePressure(projectedPosition.x, span: width, inset: inset),
                edgePressure(projectedPosition.y, span: height, inset: inset)
            )
            course += edgeForce * 2.82

            var avoidance = SIMD2<Double>.zero
            for other in positions.indices where other != index {
                let depthDifference = abs(shark.depth - fish[other].depth)
                guard depthDifference < 0.29 else { continue }
                let offset = projectedPosition - predictions[other]
                let safeDistance = min((length + lengths[other]) * 0.29, min(width, height) * 0.31)
                let squared = simd_length_squared(offset)
                if squared > 0.01 && squared < safeDistance * safeDistance {
                    let distance = sqrt(squared)
                    let pressure = 1 - distance / safeDistance
                    let overlap = 1 - depthDifference / 0.29
                    avoidance += (offset / distance) * pressure * pressure * overlap
                }
            }
            course += avoidance * 2.9

            if let cursor {
                startle(&shark, at: cursor, facing: heading, length: length, edge: edgeForce)
            } else {
                shark.nearCursor = false
            }
            let escaping = elapsed < shark.escapeEnds
            if escaping {
                course += direction(shark.escapeHeading) * 2.55
            }

            var chasing = false
            if !escaping && shark.alarm < 0.2, let current = chase, current.follower == shark.id,
               let targetIndex, targetIndex != index {
                let offset = predictions[targetIndex] - position
                let distance = simd_length(offset)
                if distance > (length + lengths[targetIndex]) * 0.30,
                   distance < min(width, height) * 0.73 {
                    course += offset / distance * 1.13
                    chasing = true
                }
            }

            shark.alarm *= exp(-dt * (escaping ? 0.66 : 2.35))
            if simd_length_squared(course) > 0.0001 {
                let desired = atan2(course.y, course.x)
                let delta = angleBetween(shark.heading, desired)
                let turnLimit = (0.83 + 2.10 * shark.alarm + 0.44 * simd_length(edgeForce)) * style.turn
                let targetRate = min(max(delta * (escaping ? 4.55 : 2.56), -turnLimit), turnLimit)
                shark.turnRate += (targetRate - shark.turnRate) * (1 - exp(-dt * (escaping ? 15 : 6.4)))
                shark.heading += shark.turnRate * dt
                shark.heading = atan2(sin(shark.heading), cos(shark.heading))
                if escaping || simd_length_squared(edgeForce) > 0.42 {
                    shark.wanderedHeading += angleBetween(shark.wanderedHeading, shark.heading) * (1 - exp(-dt * 2.4))
                }
            }

            let depth = shark.restingDepth + 0.111 * sin(shark.depthPhase + elapsed * 0.22)
            shark.depth = min(max(depth, 0.045), 0.94)
            let pulse = 0.068 * sin(2 * .pi * shark.phase)
            let desiredSpeed = cruise * style.cruise * (1.13 - shark.depth * 0.42)
                * (1 + pulse + shark.alarm * 0.92 + (chasing ? 0.33 : 0))
            shark.speed += (desiredSpeed - shark.speed) * (1 - exp(-dt * (escaping ? 8 : 2.8)))
            shark.phase += dt * style.beats * (1 + shark.alarm * 0.60 + (chasing ? 0.12 : 0))
            shark.phase -= floor(shark.phase)
            shark.position += direction(shark.heading) * shark.speed * dt

            let margin = length * 0.55
            shark.position.x = min(max(shark.position.x, -margin), width + margin)
            shark.position.y = min(max(shark.position.y, -margin), height + margin)
            fish[index] = shark
        }
    }

    private func startle(_ shark: inout SwimmingShark, at cursor: SIMD2<Double>,
                         facing: SIMD2<Double>, length: Double, edge: SIMD2<Double>) {
        let offset = cursor - shark.position
        let projection = simd_dot(offset, facing)
        let nearest = shark.position + facing * min(max(projection, -0.33 * length), 0.44 * length)
        let away = nearest - cursor
        let distance = simd_length(away)
        let radius = min(max(19 + length * 0.135, 28), 83)
        if distance > radius * 1.48 { shark.nearCursor = false }
        guard distance < radius, !shark.nearCursor, elapsed >= shark.nextStartle else { return }

        let tangent = SIMD2(-facing.y, facing.x)
        let side = simd_dot(away, tangent)
        let turnSide = abs(side) < 1 ? (shark.id.isMultiple(of: 2) ? -1.0 : 1.0) : (side < 0 ? -1.0 : 1.0)
        let flee = facing * 0.66 + tangent * turnSide * 1.38 + edge * 1.85
        shark.escapeHeading = atan2(flee.y, flee.x)
        shark.escapeEnds = elapsed + 0.58
        shark.nextStartle = elapsed + 1.65
        shark.nearCursor = true
        shark.alarm = max(shark.alarm, 0.78 + (1 - distance / radius) * 0.22)
    }

    private func spawn(_ species: SharkSpecies, featured: Bool) -> SwimmingShark {
        identifier += 1
        let width = Double(size.width)
        let height = Double(size.height)
        let depth: Double
        let position: SIMD2<Double>
        let heading: Double
        let sizeFactor: Double
        if featured {
            let placement: (Double, Double, Double, Double)
            switch species {
            case .hammerhead: placement = (0.39, 0.59, 0.41, 0.13)
            case .white: placement = (0.76, 0.32, 2.78, 0.47)
            case .whale: placement = (0.69, 0.81, -2.87, 0.60)
            case .thresher: placement = (0.20, 0.28, 0.05, 0.64)
            }
            position = SIMD2(placement.0 * width, placement.1 * height)
            heading = placement.2
            depth = placement.3
            sizeFactor = 1
        } else {
            let edge = Int.random(in: 0..<4)
            let along = Double.random(in: 0.13...0.87)
            let inset = min(width, height) * 0.036
            switch edge {
            case 0: position = SIMD2(-inset, height * along)
            case 1: position = SIMD2(width + inset, height * along)
            case 2: position = SIMD2(width * along, -inset)
            default: position = SIMD2(width * along, height + inset)
            }
            let towardMiddle = SIMD2(width * 0.5, height * 0.5) - position
            heading = atan2(towardMiddle.y, towardMiddle.x)
            depth = Double.random(in: 0.28...0.83)
            sizeFactor = Double.random(in: 0.81...1.10)
        }
        return SwimmingShark(
            id: identifier, species: species, sizeVariation: sizeFactor, restingDepth: depth,
            depthPhase: Double.random(in: 0..<(2 * .pi)), position: position,
            heading: heading, wanderedHeading: heading, nextWander: elapsed + Double.random(in: 3.3...5.9),
            speed: min(max(height * 0.057, 31), 73) * species.swimming.cruise,
            phase: Double.random(in: 0..<1), depth: depth
        )
    }

    private func updateChase() {
        if let chase, elapsed >= chase.until {
            self.chase = nil
        }
        guard chase == nil, elapsed >= nextChase else { return }
        nextChase = elapsed + Double.random(in: 17...32)
        let candidates = fish.filter { $0.alarm < 0.12 && $0.species != .whale }
        guard let follower = candidates.randomElement() else { return }
        let span = Double(min(size.width, size.height))
        let near = fish.filter {
            guard $0.id != follower.id, $0.alarm < 0.12, abs($0.depth - follower.depth) < 0.27 else { return false }
            let distance = simd_length($0.position - follower.position)
            return distance < span * 0.67 && distance > span * 0.14
        }
        if let leader = near.randomElement() {
            chase = Chase(follower: follower.id, leader: leader.id, until: elapsed + Double.random(in: 2.7...4.9))
        }
    }

    private func direction(_ angle: Double) -> SIMD2<Double> {
        SIMD2(cos(angle), sin(angle))
    }

    private func angleBetween(_ from: Double, _ to: Double) -> Double {
        let delta = to - from
        return atan2(sin(delta), cos(delta))
    }

    private func edgePressure(_ coordinate: Double, span: Double, inset: Double) -> Double {
        let low = max(0, (inset - coordinate) / inset)
        let high = max(0, (coordinate - span + inset) / inset)
        return low * low - high * high
    }
}
