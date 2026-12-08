import SwiftUI
import UIKit

struct SpatialRootView: View {
    @Environment(SpatialState.self) private var spatial
    @Environment(MotionEngine.self) private var motion
    @Environment(CameraController.self) private var camera
    @Environment(HandInputController.self) private var hand
    @Environment(KeyboardController.self) private var keyboard
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var focusPoint: CGPoint?
    @State private var focusID = UUID()

    var body: some View {
        ZStack {
            EnvironmentBackground(mode: spatial.environmentMode)
                .ignoresSafeArea()

            // AnyLayout keeps app state when the phone rotates.
            let isLandscape = verticalSizeClass == .compact
            let layout = isLandscape
                ? AnyLayout(HStackLayout(spacing: 12))
                : AnyLayout(VStackLayout(spacing: 12))
            layout {
                windowStage
                SpatialDockView(isVertical: isLandscape)
                    .environment(\.handLayer, 1)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)

            if spatial.showControlCenter {
                Color.black.opacity(0.3)
                    .ignoresSafeArea()
                    .onTapGesture { dismissControlCenter() }
                    .handTap { dismissControlCenter() }
                    .environment(\.handLayer, 2)
                    .transition(.opacity)
                SpatialControlCenterView(onClose: dismissControlCenter)
                    .environment(\.handLayer, 2)
                    .padding(16)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                    .zIndex(1)
            }

            if keyboard.isVisible {
                Color.black.opacity(0.3)
                    .ignoresSafeArea()
                    .onTapGesture { keyboard.hide() }
                    .handTap { keyboard.hide() }
                    .environment(\.handLayer, 2)
                SpatialKeyboardView()
                    .environment(\.handLayer, 2)
                    .padding(6)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .zIndex(1.5)
            }

            if spatial.showReticle || spatial.handTrackingEnabled {
                SpatialReticleView(focusPoint: focusPoint, pulseID: focusID)
                    .ignoresSafeArea()
                    .zIndex(2)
            }
        }
        .background {
            Color.clear
                .ignoresSafeArea()
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { size in
                    hand.viewport = size
                    updateOrientation()
                }
        }
        .onAppear {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            // Pinching must not let the screen dim, since nobody is touching it.
            UIApplication.shared.isIdleTimerDisabled = true
            camera.onHand = { sample in
                guard spatial.handTrackingEnabled else { return }
                hand.reach = spatial.handReach
                hand.pinchThreshold = spatial.pinchSensitivity
                hand.dwellEnabled = spatial.dwellClickEnabled
                hand.process(sample)
            }
            hand.minimumLayer = { spatial.showControlCenter || keyboard.isVisible ? 2 : 0 }
            updateCamera()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            updateOrientation()
        }
        .onChange(of: spatial.handTrackingEnabled) {
            hand.reset()
            updateCamera()
        }
        .onChange(of: spatial.environmentMode) { updateCamera() }
        .onChange(of: spatial.activeApp) { keyboard.hide() }
        .onChange(of: scenePhase) { updateCamera() }
        .simultaneousGesture(
            SpatialTapGesture(coordinateSpace: .global).onEnded { value in
                focusPoint = value.location
                focusID = UUID()
            }
        )
        .task(id: focusID) {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { focusPoint = nil }
        }
        .onChange(of: spatial.recenterTrigger) {
            motion.recenter()
            focusPoint = nil
        }
    }

    private var windowStage: some View {
        GeometryReader { proxy in
            ZStack {
                ForEach(spatial.openWindows) { app in
                    if !spatial.minimizedWindows.contains(app) {
                        let isActive = app == spatial.activeApp
                        let order = Double(spatial.openWindows.firstIndex(of: app) ?? 0)
                        let frame = spatial.geometry(for: app, in: proxy.size)
                        appView(app, isActive: isActive)
                            .frame(width: frame.width, height: frame.height)
                            .spatialWindow(app, bounds: proxy.size)
                            .environment(\.handEnabled, isActive)
                            .zIndex(order + (isActive ? 100 : 0))
                            .transition(.scale(scale: 0.86).combined(with: .opacity))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(duration: 0.35), value: spatial.activeApp)
            .animation(.spring(duration: 0.35), value: spatial.openWindows)
            .animation(.spring(duration: 0.25), value: spatial.minimizedWindows)
        }
    }

    @ViewBuilder
    private func appView(_ app: SpatialAppID, isActive: Bool) -> some View {
        switch app {
        case .launcher: LauncherAppView()
        case .calculator: CalculatorAppView()
        case .photos: PhotosAppView()
        case .maps: MapsAppView()
        case .draw: DrawAppView()
        case .clock: ClockAppView()
        case .calendar: CalendarAppView()
        case .game: GameAppView()
        case .browser:
            SpatialWebAppView(homeAddress: "https://www.google.com", showsAddressBar: true, isActive: isActive)
        case .youtube:
            SpatialWebAppView(homeAddress: "https://m.youtube.com", showsAddressBar: false, isActive: isActive)
        case .notes: SpatialNotesAppView()
        case .stage3d: Spatial3DStageView(isActive: isActive)
        case .media: SpatialMediaAppView(isActive: isActive)
        }
    }

    private func updateCamera() {
        let isNeeded = spatial.handTrackingEnabled || spatial.environmentMode == .cameraPassthrough
        if isNeeded && scenePhase != .background {
            camera.start()
        } else {
            camera.stop()
            hand.reset()
        }
    }

    private func updateOrientation() {
        // The scene reports its new orientation slightly after the rotation starts.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            guard let orientation = scene?.interfaceOrientation, orientation != motion.orientation
                    || camera.rotationAngle != angle(for: orientation) else { return }
            motion.orientation = orientation
            motion.recenter()
            camera.setRotation(angle(for: orientation))
            hand.reset()
        }
    }

    private func angle(for orientation: UIInterfaceOrientation) -> CGFloat {
        switch orientation {
        case .landscapeRight: return 0
        case .landscapeLeft: return 180
        default: return 90
        }
    }

    private func dismissControlCenter() {
        withAnimation(.spring(duration: 0.35)) {
            spatial.showControlCenter = false
        }
    }
}

private struct EnvironmentBackground: View {
    let mode: SpatialEnvironment

    var body: some View {
        switch mode {
        case .auroraDark:
            ZStack {
                Color(red: 0.03, green: 0.04, blue: 0.10)
                glow(.teal, x: -120, y: -260)
                glow(.indigo, x: 140, y: -40)
                glow(.purple, x: -80, y: 300)
            }
        case .deepCosmos:
            ZStack {
                RadialGradient(colors: [Color(red: 0.10, green: 0.07, blue: 0.24), .black],
                               center: .center, startRadius: 20, endRadius: 600)
                StarField()
            }
        case .minimalStudio:
            LinearGradient(colors: [Color(white: 0.42), Color(white: 0.20), Color(white: 0.10)],
                           startPoint: .top, endPoint: .bottom)
        case .cameraPassthrough:
            CameraPassthroughView()
        }
    }

    private func glow(_ color: Color, x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(color.opacity(0.55))
            .frame(width: 340, height: 340)
            .blur(radius: 100)
            .offset(x: x, y: y)
    }
}

private struct StarField: View {
    var body: some View {
        Canvas { context, size in
            for index in 0..<160 {
                // Deterministic scatter so stars do not move between redraws.
                let x = CGFloat((index * 7919) % 997) / 997 * size.width
                let y = CGFloat((index * 6007) % 991) / 991 * size.height
                let radius = CGFloat(index % 3 + 1) * 0.6
                let rect = CGRect(x: x, y: y, width: radius, height: radius)
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.3 + Double(index % 5) * 0.14)))
            }
        }
        .modifier(ParallaxEffect(strength: -0.8))
    }
}
