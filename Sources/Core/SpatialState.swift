import Observation
import SwiftUI
import UIKit

struct SpatialWindowGeometry: Codable, Equatable {
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat

    static func initial(in bounds: CGSize, index: Int = 0) -> SpatialWindowGeometry {
        let width = max(280, min(bounds.width * 0.78, 760))
        let height = max(300, min(bounds.height * 0.68, 680))
        let step = CGFloat(index % 5) * 24
        return .init(x: step, y: step, width: width, height: height)
    }

    func clamped(to bounds: CGSize) -> SpatialWindowGeometry {
        let minWidth: CGFloat = 260
        let minHeight: CGFloat = 220
        let w = min(max(minWidth, width), max(minWidth, bounds.width - 16))
        let h = min(max(minHeight, height), max(minHeight, bounds.height - 16))
        let maxX = max(0, (bounds.width - w) / 2)
        let maxY = max(0, (bounds.height - h) / 2)
        return .init(x: min(max(-maxX, x), maxX),
                     y: min(max(-maxY, y), maxY), width: w, height: h)
    }
}

enum SpatialAppID: String, CaseIterable, Identifiable {
    case launcher, browser, youtube, notes, stage3d, media
    case calculator, photos, maps, draw, clock, calendar, game

    var id: String { rawValue }

    var title: String {
        switch self {
        case .launcher: return "Home"
        case .browser: return "Browser"
        case .youtube: return "YouTube"
        case .calculator: return "Calculator"
        case .photos: return "Photos"
        case .maps: return "Maps"
        case .draw: return "Draw"
        case .clock: return "Clock"
        case .calendar: return "Calendar"
        case .game: return "XO"
        case .notes: return "Notes"
        case .stage3d: return "3D Stage"
        case .media: return "Media"
        }
    }

    var symbol: String {
        switch self {
        case .launcher: return "circle.grid.3x3.fill"
        case .browser: return "safari"
        case .youtube: return "play.rectangle.fill"
        case .calculator: return "plus.forwardslash.minus"
        case .photos: return "photo.on.rectangle"
        case .maps: return "map.fill"
        case .draw: return "scribble.variable"
        case .clock: return "clock.fill"
        case .calendar: return "calendar"
        case .game: return "number"
        case .notes: return "note.text"
        case .stage3d: return "cube.transparent"
        case .media: return "play.circle.fill"
        }
    }

    var isWeb: Bool { self == .browser || self == .youtube }

    var tint: Color {
        switch self {
        case .launcher: return .blue
        case .browser: return .cyan
        case .youtube: return .red
        case .calculator: return .gray
        case .photos: return .green
        case .maps: return .mint
        case .draw: return .indigo
        case .clock: return .teal
        case .calendar: return .red
        case .game: return .brown
        case .notes: return .orange
        case .stage3d: return .purple
        case .media: return .pink
        }
    }
}

enum SpatialEnvironment: String, CaseIterable, Identifiable {
    case auroraDark, deepCosmos, minimalStudio, cameraPassthrough
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auroraDark: return "Aurora Dark"
        case .deepCosmos: return "Deep Cosmos"
        case .minimalStudio: return "Studio"
        case .cameraPassthrough: return "Passthrough"
        }
    }
    var symbol: String {
        switch self {
        case .auroraDark: return "sparkles"
        case .deepCosmos: return "moon.stars.fill"
        case .minimalStudio: return "square.on.square"
        case .cameraPassthrough: return "camera.fill"
        }
    }
}

@Observable
final class SpatialState {
    private let geometryDefaultsKey = "VisionSpatial.WindowGeometry.v2"
    var activeApp: SpatialAppID = .launcher
    var openWindows: [SpatialAppID] = [.launcher]
    var minimizedWindows: Set<SpatialAppID> = []
    var windowGeometry: [String: SpatialWindowGeometry] = [:] {
        didSet { persistWindowGeometry() }
    }
    var environmentMode: SpatialEnvironment = .cameraPassthrough
    var handTrackingEnabled = true
    var dwellClickEnabled = true
    var handReach = 1.3
    var pinchSensitivity = 0.38
    var parallaxEnabled = false
    var parallaxSensitivity = 1.0
    var windowDepthScale = 1.0
    var windowOpacity = 0.9
    var showReticle = true
    var showControlCenter = false
    var hapticsEnabled = true { didSet { Haptics.isEnabled = hapticsEnabled } }
    var recenterTrigger = UUID()
    private var lastVirtualEnvironment: SpatialEnvironment = .auroraDark

    init() {
        if let data = UserDefaults.standard.data(forKey: geometryDefaultsKey),
           let saved = try? JSONDecoder().decode([String: SpatialWindowGeometry].self, from: data) {
            windowGeometry = saved
        }
    }

    var isPassthroughOn: Bool {
        get { environmentMode == .cameraPassthrough }
        set {
            if newValue { select(.cameraPassthrough) }
            else if environmentMode == .cameraPassthrough { environmentMode = lastVirtualEnvironment }
        }
    }

    func select(_ environment: SpatialEnvironment) {
        if environment != .cameraPassthrough { lastVirtualEnvironment = environment }
        environmentMode = environment
    }

    func geometry(for app: SpatialAppID, in bounds: CGSize) -> SpatialWindowGeometry {
        (windowGeometry[app.rawValue] ?? .initial(in: bounds, index: openWindows.firstIndex(of: app) ?? 0)).clamped(to: bounds)
    }

    func setGeometry(_ geometry: SpatialWindowGeometry, for app: SpatialAppID, in bounds: CGSize) {
        windowGeometry[app.rawValue] = geometry.clamped(to: bounds)
    }

    func activate(_ app: SpatialAppID) {
        guard openWindows.contains(app) else { return }
        minimizedWindows.remove(app)
        activeApp = app
        showControlCenter = false
        if let index = openWindows.firstIndex(of: app) {
            openWindows.append(openWindows.remove(at: index))
        }
    }

    func open(_ app: SpatialAppID) {
        if !openWindows.contains(app) { openWindows.append(app) }
        minimizedWindows.remove(app)
        activeApp = app
        showControlCenter = false
    }

    func minimize(_ app: SpatialAppID? = nil) {
        let target = app ?? activeApp
        minimizedWindows.insert(target)
        activeApp = openWindows.reversed().first(where: { !minimizedWindows.contains($0) }) ?? .launcher
    }

    func close(_ app: SpatialAppID) {
        guard app != .launcher else { return }
        openWindows.removeAll { $0 == app }
        minimizedWindows.remove(app)
        windowGeometry[app.rawValue] = nil
        if activeApp == app { activeApp = openWindows.reversed().first(where: { !minimizedWindows.contains($0) }) ?? .launcher }
    }

    func recenter() {
        windowGeometry = [:]
        recenterTrigger = UUID()
    }

    private func persistWindowGeometry() {
        guard let data = try? JSONEncoder().encode(windowGeometry) else { return }
        UserDefaults.standard.set(data, forKey: geometryDefaultsKey)
    }

    func resetAllSettings() {
        select(.cameraPassthrough)
        handTrackingEnabled = true
        dwellClickEnabled = true
        handReach = 1.3
        pinchSensitivity = 0.38
        parallaxEnabled = false
        parallaxSensitivity = 1.0
        windowDepthScale = 1.0
        windowOpacity = 0.9
        showReticle = true
        hapticsEnabled = true
        recenter()
    }
}

enum Haptics {
    static var isEnabled = true
    static func tap() { impact(.light) }
    static func heavy() { impact(.medium) }
    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard isEnabled else { return }
        Task { @MainActor in UIImpactFeedbackGenerator(style: style).impactOccurred() }
    }
}
