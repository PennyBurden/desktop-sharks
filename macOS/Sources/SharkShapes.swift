import CoreGraphics

enum SharkProjection: Hashable {
    case overhead, profile, approaching, receding
}

struct SharkForm {
    let body: CGPath
    let fins: [CGPath]
    let eyes: [CGPoint]
    let gills: ClosedRange<CGFloat>?
}

// The longitudinal drawings have their nose on the right. Widths in the
// overhead drawings describe the fish itself, including each paired fin.
enum SharkShapes {
    static func form(of species: SharkSpecies, projection: SharkProjection) -> SharkForm {
        switch projection {
        case .overhead: overhead(species)
        case .profile: profile(species)
        case .approaching: endOn(species, towardsViewer: true)
        case .receding: endOn(species, towardsViewer: false)
        }
    }

    private static func overhead(_ species: SharkSpecies) -> SharkForm {
        switch species {
        case .hammerhead:
            let body = symmetric(from: point(0.984, 0), [
                curve(0.988, 0.074, 1.032, 0.218, 1.002, 0.294),
                curve(0.985, 0.330, 0.922, 0.338, 0.879, 0.310),
                curve(0.846, 0.287, 0.803, 0.241, 0.815, 0.198),
                curve(0.830, 0.139, 0.773, 0.086, 0.682, 0.090),
                curve(0.526, 0.100, 0.410, 0.151, 0.229, 0.151),
                curve(-0.035, 0.157, -0.314, 0.120, -0.496, 0.074),
                curve(-0.635, 0.040, -0.725, 0.027, -0.873, 0.030),
                curve(-0.967, 0.024, -1.025, 0.012, -1.052, 0)
            ])
            let pectoral = closed(from: point(0.353, 0.120), [
                curve(0.274, 0.186, 0.062, 0.335, -0.110, 0.394),
                curve(-0.140, 0.404, -0.142, 0.387, -0.134, 0.361),
                curve(-0.073, 0.280, -0.133, 0.229, -0.275, 0.170),
                curve(-0.308, 0.155, -0.321, 0.134, -0.304, 0.101)
            ])
            return SharkForm(
                body: body, fins: paired(pectoral) + paired(pelvic(at: -0.43, height: 0.166)),
                eyes: [point(0.937, 0.282), point(0.937, -0.282)], gills: 0.37...0.54
            )
        case .white:
            let body = symmetric(from: point(1.002, 0), [
                curve(1.004, 0.058, 0.888, 0.124, 0.791, 0.158),
                curve(0.610, 0.223, 0.436, 0.244, 0.234, 0.213),
                curve(-0.063, 0.183, -0.283, 0.152, -0.468, 0.084),
                curve(-0.632, 0.036, -0.743, 0.022, -0.847, 0.034),
                curve(-0.942, 0.029, -1.030, 0.016, -1.051, 0)
            ])
            let pectoral = closed(from: point(0.374, 0.181), [
                curve(0.256, 0.232, 0.042, 0.371, -0.159, 0.413),
                curve(-0.197, 0.420, -0.198, 0.400, -0.179, 0.372),
                curve(-0.132, 0.291, -0.170, 0.226, -0.305, 0.171),
                curve(-0.329, 0.159, -0.329, 0.143, -0.332, 0.116)
            ])
            return SharkForm(
                body: body, fins: paired(pectoral) + paired(pelvic(at: -0.41, height: 0.160)),
                eyes: [point(0.814, 0.115), point(0.814, -0.115)], gills: 0.39...0.59
            )
        case .whale:
            let body = symmetric(from: point(1.004, 0), [
                curve(1.005, 0.112, 0.996, 0.182, 0.968, 0.217),
                curve(0.915, 0.272, 0.792, 0.284, 0.649, 0.266),
                curve(0.441, 0.263, 0.313, 0.270, 0.148, 0.243),
                curve(-0.107, 0.208, -0.336, 0.148, -0.529, 0.086),
                curve(-0.664, 0.048, -0.785, 0.026, -0.878, 0.030),
                curve(-0.986, 0.029, -1.044, 0.015, -1.074, 0)
            ])
            let pectoral = closed(from: point(0.484, 0.211), [
                curve(0.331, 0.249, 0.174, 0.388, 0.062, 0.429),
                curve(0.036, 0.441, 0.027, 0.425, 0.025, 0.404),
                curve(0.014, 0.333, -0.049, 0.285, -0.153, 0.235),
                curve(-0.181, 0.217, -0.208, 0.189, -0.214, 0.160)
            ])
            return SharkForm(
                body: body, fins: paired(pectoral) + paired(pelvic(at: -0.38, height: 0.171)),
                eyes: [point(0.901, 0.224), point(0.901, -0.224)], gills: 0.37...0.56
            )
        case .thresher:
            let body = symmetric(from: point(0.997, 0), [
                curve(1.000, 0.052, 0.904, 0.105, 0.813, 0.123),
                curve(0.693, 0.162, 0.534, 0.185, 0.361, 0.173),
                curve(0.133, 0.159, -0.035, 0.106, -0.196, 0.061),
                curve(-0.340, 0.021, -0.411, 0.027, -0.503, 0.032),
                curve(-0.726, 0.032, -0.998, 0.028, -1.118, 0.008),
                curve(-1.140, 0.004, -1.142, 0.002, -1.145, 0)
            ])
            let pectoral = closed(from: point(0.464, 0.138), [
                curve(0.375, 0.188, 0.223, 0.301, 0.069, 0.360),
                curve(0.044, 0.369, 0.036, 0.353, 0.047, 0.334),
                curve(0.077, 0.281, 0.052, 0.225, -0.040, 0.173),
                curve(-0.093, 0.144, -0.150, 0.114, -0.158, 0.087)
            ])
            return SharkForm(
                body: body, fins: paired(pectoral) + paired(pelvic(at: -0.21, height: 0.133)),
                eyes: [point(0.835, 0.084), point(0.835, -0.084)], gills: 0.46...0.63
            )
        }
    }

    private static func profile(_ species: SharkSpecies) -> SharkForm {
        let body: CGPath
        let dorsal: CGPath
        let tail: CGPath
        let pectoral: CGPath
        let eye: CGPoint
        let gills: ClosedRange<CGFloat>

        switch species {
        case .hammerhead:
            body = closed(from: point(1.018, 0.033), [
                curve(1.016, 0.093, 0.952, 0.105, 0.813, 0.096),
                curve(0.684, 0.088, 0.565, 0.142, 0.371, 0.157),
                curve(0.116, 0.192, -0.208, 0.101, -0.438, 0.044),
                curve(-0.614, 0.004, -0.766, 0.013, -0.903, 0.029),
                curve(-0.901, 0.001, -0.890, -0.021, -0.867, -0.042),
                curve(-0.552, -0.032, -0.328, -0.079, -0.105, -0.128),
                curve(0.179, -0.188, 0.428, -0.166, 0.632, -0.105),
                curve(0.747, -0.077, 0.885, -0.055, 1.014, -0.039),
                curve(1.032, -0.019, 1.032, 0.010, 1.018, 0.033)
            ])
            dorsal = closed(from: point(0.368, 0.135), [
                curve(0.245, 0.184, 0.190, 0.368, 0.066, 0.484),
                curve(0.034, 0.512, 0.014, 0.529, -0.006, 0.535),
                curve(0.050, 0.371, -0.074, 0.181, -0.218, 0.113)
            ])
            tail = fork(top: point(-1.070, 0.396), bottom: point(-1.005, -0.249), root: -0.84)
            pectoral = sideFin(root: 0.43, tip: point(0.009, -0.337))
            eye = point(0.918, 0.022)
            gills = 0.39...0.56
        case .white:
            body = closed(from: point(1.019, 0.035), [
                curve(0.960, 0.108, 0.852, 0.160, 0.728, 0.191),
                curve(0.530, 0.235, 0.347, 0.229, 0.158, 0.193),
                curve(-0.091, 0.163, -0.298, 0.100, -0.459, 0.063),
                curve(-0.648, 0.016, -0.733, 0.022, -0.905, 0.035),
                curve(-0.905, 0.004, -0.895, -0.025, -0.867, -0.041),
                curve(-0.650, -0.033, -0.469, -0.106, -0.287, -0.157),
                curve(0.006, -0.237, 0.283, -0.244, 0.572, -0.166),
                curve(0.665, -0.142, 0.723, -0.107, 0.772, -0.092),
                curve(0.711, -0.066, 0.798, -0.052, 0.869, -0.047),
                curve(0.950, -0.042, 1.011, -0.024, 1.019, 0.035)
            ])
            dorsal = closed(from: point(0.381, 0.196), [
                curve(0.268, 0.243, 0.167, 0.443, 0.067, 0.475),
                curve(0.043, 0.480, 0.047, 0.447, 0.052, 0.404),
                curve(0.056, 0.313, -0.009, 0.233, -0.159, 0.158)
            ])
            tail = fork(top: point(-1.084, 0.386), bottom: point(-1.090, -0.348), root: -0.84)
            pectoral = sideFin(root: 0.44, tip: point(-0.054, -0.424))
            eye = point(0.839, 0.087)
            gills = 0.37...0.56
        case .whale:
            body = closed(from: point(1.017, 0.047), [
                curve(1.011, 0.122, 0.943, 0.180, 0.804, 0.187),
                curve(0.621, 0.197, 0.479, 0.258, 0.219, 0.233),
                curve(-0.035, 0.222, -0.306, 0.123, -0.526, 0.061),
                curve(-0.673, 0.032, -0.755, 0.025, -0.893, 0.040),
                curve(-0.907, 0.005, -0.903, -0.027, -0.871, -0.047),
                curve(-0.653, -0.049, -0.511, -0.101, -0.298, -0.164),
                curve(-0.051, -0.250, 0.302, -0.261, 0.585, -0.215),
                curve(0.809, -0.193, 0.974, -0.117, 1.011, -0.063),
                curve(1.032, -0.029, 1.027, 0.013, 1.017, 0.047)
            ])
            dorsal = closed(from: point(0.126, 0.203), [
                curve(0.031, 0.266, -0.032, 0.384, -0.108, 0.425),
                curve(-0.141, 0.422, -0.115, 0.358, -0.170, 0.269),
                curve(-0.211, 0.209, -0.264, 0.191, -0.319, 0.153)
            ])
            tail = fork(top: point(-1.086, 0.343), bottom: point(-1.024, -0.306), root: -0.835)
            pectoral = sideFin(root: 0.50, tip: point(0.045, -0.387))
            eye = point(0.904, 0.048)
            gills = 0.41...0.60
        case .thresher:
            body = closed(from: point(1.018, 0.019), [
                curve(0.998, 0.094, 0.919, 0.154, 0.805, 0.170),
                curve(0.643, 0.189, 0.471, 0.215, 0.275, 0.162),
                curve(0.100, 0.123, -0.044, 0.065, -0.185, 0.028),
                curve(-0.320, 0.006, -0.394, 0.015, -0.538, 0.043),
                curve(-0.550, 0.011, -0.536, -0.020, -0.508, -0.039),
                curve(-0.292, -0.038, -0.126, -0.115, 0.065, -0.145),
                curve(0.295, -0.196, 0.547, -0.194, 0.727, -0.137),
                curve(0.843, -0.106, 0.980, -0.061, 1.018, 0.019)
            ])
            dorsal = closed(from: point(0.388, 0.148), [
                curve(0.288, 0.200, 0.199, 0.369, 0.119, 0.393),
                curve(0.125, 0.268, 0.052, 0.184, -0.063, 0.099)
            ])
            tail = closed(from: point(-0.422, 0.010), [
                curve(-0.533, 0.114, -0.590, 0.211, -0.719, 0.318),
                curve(-0.858, 0.421, -1.005, 0.440, -1.148, 0.387),
                curve(-0.947, 0.389, -0.833, 0.252, -0.728, 0.152),
                curve(-0.632, 0.052, -0.598, -0.002, -0.586, -0.062),
                curve(-0.587, -0.139, -0.649, -0.218, -0.716, -0.276),
                curve(-0.730, -0.195, -0.690, -0.097, -0.643, -0.058),
                curve(-0.547, -0.048, -0.459, -0.045, -0.403, -0.036)
            ])
            pectoral = sideFin(root: 0.49, tip: point(0.021, -0.335))
            eye = point(0.849, 0.073)
            gills = 0.46...0.65
        }

        let smallFinRoot = species == .thresher ? -0.23 : -0.50
        let pelvic = sideFin(root: smallFinRoot + 0.13, tip: point(smallFinRoot - 0.22, -0.167), top: -0.039)
        let secondDorsal = closed(from: point(smallFinRoot + 0.08, 0.041), [
            curve(smallFinRoot + 0.01, 0.067, smallFinRoot - 0.07, 0.158, smallFinRoot - 0.106, 0.162),
            curve(smallFinRoot - 0.090, 0.112, smallFinRoot - 0.124, 0.065, smallFinRoot - 0.208, 0.037)
        ])
        return SharkForm(body: body, fins: [dorsal, tail, pelvic, secondDorsal, pectoral], eyes: [eye], gills: gills)
    }

    private static func endOn(_ species: SharkSpecies, towardsViewer: Bool) -> SharkForm {
        let width: CGFloat = species == .whale ? 0.259 : 0.183
        let brow: CGFloat = species == .whale ? 0.101 : 0.123
        let belly: CGFloat = species == .whale ? -0.153 : -0.104
        let head: CGPath
        if species == .hammerhead {
            head = closed(from: point(-0.321, 0.054), [
                curve(-0.322, 0.110, -0.215, 0.126, -0.139, 0.108),
                curve(-0.067, 0.115, -0.066, 0.150, 0, 0.139),
                curve(0.066, 0.150, 0.067, 0.115, 0.139, 0.108),
                curve(0.215, 0.126, 0.322, 0.110, 0.321, 0.054),
                curve(0.310, -0.001, 0.218, -0.016, 0.142, -0.004),
                curve(0.127, -0.082, 0.083, -0.103, 0, -0.103),
                curve(-0.083, -0.103, -0.127, -0.082, -0.142, -0.004),
                curve(-0.218, -0.016, -0.310, -0.001, -0.321, 0.054)
            ])
        } else {
            head = closed(from: point(0, brow), [
                curve(width * 0.62, brow, width, 0.118, width, 0.006),
                curve(width * 1.013, belly * 0.75, width * 0.62, belly, 0, belly),
                curve(-width * 0.62, belly, -width * 1.013, belly * 0.75, -width, 0.006),
                curve(-width, 0.118, -width * 0.62, brow, 0, brow)
            ])
        }
        let fin = closed(from: point(0.075, -0.016), [
            curve(0.161, -0.059, 0.287, -0.021, 0.374, -0.114),
            curve(0.388, -0.143, 0.289, -0.135, 0.214, -0.133),
            curve(0.116, -0.129, 0.070, -0.104, 0.042, -0.080)
        ])
        let dorsal = closed(from: point(-0.049, 0.091), [
            curve(-0.033, 0.174, -0.017, 0.253, 0.014, species == .hammerhead ? 0.304 : 0.240),
            curve(0.033, 0.207, 0.020, 0.148, 0.064, 0.092)
        ])
        let eyeX = species == .hammerhead ? 0.276 : width * 0.77
        let eyes = towardsViewer ? [point(-eyeX, 0.043), point(eyeX, 0.043)] : []
        return SharkForm(body: head, fins: paired(fin, acrossHorizontalAxis: false) + [dorsal], eyes: eyes, gills: nil)
    }

    private static func pelvic(at root: CGFloat, height: CGFloat) -> CGPath {
        closed(from: CGPoint(x: root, y: 0.060), [
            curve(root - 0.056, 0.083, root - 0.108, height, root - 0.206, height),
            curve(root - 0.253, height, root - 0.203, 0.071, root - 0.283, 0.037)
        ])
    }

    private static func fork(top: CGPoint, bottom: CGPoint, root: CGFloat) -> CGPath {
        closed(from: CGPoint(x: root + 0.09, y: 0.047), [
            curve(root - 0.022, 0.094, top.x + 0.036, top.y * 0.73, top.x, top.y),
            curve(top.x + 0.144, top.y * 0.85, root - 0.035, 0.145, root - 0.111, 0.025),
            curve(root - 0.087, -0.069, bottom.x + 0.039, bottom.y * 0.65, bottom.x, bottom.y),
            curve(bottom.x + 0.144, bottom.y * 0.86, root - 0.062, -0.068, root + 0.062, -0.042)
        ])
    }

    private static func sideFin(root: CGFloat, tip: CGPoint, top: CGFloat = 0.005) -> CGPath {
        closed(from: CGPoint(x: root, y: top), [
            curve(root - 0.042, top - 0.121, tip.x + 0.142, tip.y + 0.091, tip.x, tip.y),
            curve(tip.x - 0.036, tip.y + 0.031, tip.x + 0.031, top - 0.168, root - 0.249, top - 0.120),
            curve(root - 0.174, top - 0.105, root - 0.148, top - 0.041, root - 0.100, top + 0.008)
        ])
    }

    private static func paired(_ path: CGPath, acrossHorizontalAxis: Bool = true) -> [CGPath] {
        var flip = CGAffineTransform(scaleX: acrossHorizontalAxis ? 1 : -1, y: acrossHorizontalAxis ? -1 : 1)
        return [path, path.copy(using: &flip)!]
    }

    private struct Cubic {
        var first: CGPoint
        var second: CGPoint
        var end: CGPoint
    }

    private static func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) -> Cubic {
        Cubic(first: point(a, b), second: point(c, d), end: point(x, y))
    }

    private static func closed(from start: CGPoint, _ curves: [Cubic]) -> CGPath {
        let result = CGMutablePath()
        result.move(to: start)
        for c in curves {
            result.addCurve(to: c.end, control1: c.first, control2: c.second)
        }
        result.closeSubpath()
        return result
    }

    private static func symmetric(from start: CGPoint, _ half: [Cubic]) -> CGPath {
        var curves = half
        for index in half.indices.reversed() {
            let c = half[index]
            let end = index == 0 ? start : half[index - 1].end
            curves.append(Cubic(first: point(c.second.x, -c.second.y),
                                second: point(c.first.x, -c.first.y), end: point(end.x, -end.y)))
        }
        return closed(from: start, curves)
    }
}
