import Combine
import Foundation

enum SharkSpecies: String, CaseIterable, Codable, Identifiable {
    case hammerhead, white, whale, thresher

    var id: Self { self }

    var title: String {
        switch self {
        case .hammerhead: "锤头鲨"
        case .white: "大白鲨"
        case .whale: "鲸鲨"
        case .thresher: "长尾鲨"
        }
    }

    var swimming: SwimmingStyle {
        switch self {
        case .hammerhead:
            SwimmingStyle(length: 1.02, cruise: 1.00, beats: 0.96, turn: 1.16, tailFlex: 0.22)
        case .white:
            SwimmingStyle(length: 0.99, cruise: 1.08, beats: 0.88, turn: 0.91, tailFlex: 0.21)
        case .whale:
            SwimmingStyle(length: 1.16, cruise: 0.69, beats: 0.63, turn: 0.67, tailFlex: 0.19)
        case .thresher:
            SwimmingStyle(length: 0.98, cruise: 1.15, beats: 1.10, turn: 1.07, tailFlex: 0.33)
        }
    }
}

struct SwimmingStyle {
    var length: Double
    var cruise: Double
    var beats: Double
    var turn: Double
    var tailFlex: Double
}

enum SharkViewpoint: String, CaseIterable, Codable, Identifiable {
    case overhead, profile

    var id: Self { self }
    var title: String { self == .overhead ? "俯视" : "侧视" }
}

struct SchoolConfiguration: Codable, Equatable {
    static let capacity = 48
    static let sizeRange = 40...180
    static let initial = SchoolConfiguration(
        counts: Dictionary(uniqueKeysWithValues: SharkSpecies.allCases.map { ($0.rawValue, 1) }),
        viewpoint: .overhead
    )

    var counts: [String: Int]
    var viewpoint: SharkViewpoint
    var sizes: [String: Int]? = nil
    var cursorAvoidance: Bool? = nil

    subscript(species: SharkSpecies) -> Int {
        get { counts[species.rawValue, default: 0] }
        set { counts[species.rawValue] = newValue }
    }

    var total: Int { SharkSpecies.allCases.reduce(0) { $0 + self[$1] } }
    var reactsToCursor: Bool { cursorAvoidance ?? true }

    func sizePercent(for species: SharkSpecies?) -> Int {
        if let species { return sizes?[species.rawValue] ?? 100 }
        let values = SharkSpecies.allCases.map { sizePercent(for: $0) }
        return values.reduce(0, +) / values.count
    }

    var mixedSizes: Bool {
        Set(SharkSpecies.allCases.map { sizePercent(for: $0) }).count > 1
    }

    mutating func setSize(_ percent: Int, for species: SharkSpecies?) {
        let value = min(max(percent, Self.sizeRange.lowerBound), Self.sizeRange.upperBound)
        var updated = sizes ?? [:]
        for type in species.map({ [$0] }) ?? SharkSpecies.allCases {
            updated[type.rawValue] = value
        }
        sizes = updated
    }

    func validated() -> Self {
        var result = Self(counts: [:], viewpoint: viewpoint, cursorAvoidance: cursorAvoidance)
        var remaining = Self.capacity
        for species in SharkSpecies.allCases {
            result[species] = min(max(self[species], 0), remaining)
            remaining -= result[species]
            if let stored = sizes?[species.rawValue] { result.setSize(stored, for: species) }
        }
        return result
    }
}

struct AnimationStatus: Equatable {
    let refreshRate: Int
    let framesPerSecond: Int?
}

@MainActor
final class AnimationMetrics: ObservableObject {
    @Published var status: AnimationStatus?
}

enum WallpaperSamplingStatus {
    case staticImage
    case permissionRequired
    case reading
    case live
    case unavailable
    case unsupported

    var title: String {
        switch self {
        case .staticImage: "静态壁纸"
        case .permissionRequired: "等待系统授权"
        case .reading: "正在读取动态壁纸"
        case .live: "动态取色已生效"
        case .unavailable: "暂未读到动态壁纸"
        case .unsupported: "动态取色需要 macOS 14"
        }
    }
}

@MainActor
final class SchoolSettings: ObservableObject {
    private static let key = "schoolConfiguration.v1"
    private let preferences: UserDefaults
    @Published private(set) var configuration: SchoolConfiguration
    @Published var isPaused = false
    @Published var wallpaperSamplingStatus: WallpaperSamplingStatus?
    let animationMetrics = AnimationMetrics()

    var animationStatus: AnimationStatus? {
        get { animationMetrics.status }
        set { animationMetrics.status = newValue }
    }

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        if let data = preferences.data(forKey: Self.key),
           let stored = try? JSONDecoder().decode(SchoolConfiguration.self, from: data) {
            configuration = stored.validated()
        } else {
            configuration = .initial
        }
    }

    func add(_ species: SharkSpecies) {
        guard configuration.total < SchoolConfiguration.capacity else { return }
        var newConfiguration = configuration
        newConfiguration[species] += 1
        save(newConfiguration)
    }

    func addRandom() {
        if let species = SharkSpecies.allCases.randomElement() {
            add(species)
        }
    }

    func remove(_ species: SharkSpecies) {
        guard configuration[species] > 0 else { return }
        var newConfiguration = configuration
        newConfiguration[species] -= 1
        save(newConfiguration)
    }

    func setViewpoint(_ viewpoint: SharkViewpoint) {
        guard viewpoint != configuration.viewpoint else { return }
        var newConfiguration = configuration
        newConfiguration.viewpoint = viewpoint
        save(newConfiguration)
    }

    func setSize(_ percent: Int, for species: SharkSpecies?) {
        var updated = configuration
        updated.setSize(percent, for: species)
        if updated != configuration { save(updated) }
    }

    func setCursorAvoidance(_ enabled: Bool) {
        guard enabled != configuration.reactsToCursor else { return }
        var updated = configuration
        updated.cursorAvoidance = enabled
        save(updated)
    }

    private func save(_ newConfiguration: SchoolConfiguration) {
        if let data = try? JSONEncoder().encode(newConfiguration) {
            preferences.set(data, forKey: Self.key)
        }
        configuration = newConfiguration
    }
}
