import SwiftUI

struct GlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 32
    var opacity: Double = 1
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background { shape.fill(.ultraThinMaterial).opacity(opacity) }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.06), .white.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
    }
}

struct ParallaxEffect: ViewModifier {
    @Environment(SpatialState.self) private var spatial
    @Environment(MotionEngine.self) private var motion
    private let strength: CGFloat
    init(strength: CGFloat = 1) { self.strength = strength }
    func body(content: Content) -> some View {
        let amount = spatial.parallaxEnabled ? CGFloat(spatial.parallaxSensitivity) * strength : 0
        let roll = motion.rollOffset * amount
        let pitch = motion.pitchOffset * amount
        content
            .rotation3DEffect(.degrees(Double(roll) * 6), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(Double(-pitch) * 6), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .offset(x: roll * 12, y: pitch * 12)
    }
}

struct GlassWindowModifier: ViewModifier {
    @Environment(SpatialState.self) private var spatial
    let app: SpatialAppID
    let bounds: CGSize
    @GestureState private var dragTranslation: CGSize = .zero
    @GestureState private var resizeTranslation: CGSize = .zero
    @State private var handBase: CGSize?

    func body(content: Content) -> some View {
        let stored = spatial.geometry(for: app, in: bounds)
        let displayed = SpatialWindowGeometry(x: stored.x + dragTranslation.width,
                                              y: stored.y + dragTranslation.height,
                                              width: max(260, stored.width + resizeTranslation.width),
                                              height: max(220, stored.height + resizeTranslation.height))
        VStack(spacing: 0) {
            titleBar
            Divider().overlay(.white.opacity(0.15))
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            resizeHandle
        }
        .frame(width: displayed.width, height: displayed.height)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .modifier(GlassSurface(opacity: spatial.windowOpacity))
        .modifier(ParallaxEffect())
        .offset(x: displayed.x, y: displayed.y)
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .onTapGesture { spatial.activate(app) }
    }

    private var titleBar: some View {
        HStack(spacing: 8) {
            Image(systemName: app.symbol).foregroundStyle(app.tint)
            Text(app.title).font(.headline).lineLimit(1)
            Spacer(minLength: 4)
            barButton("arrow.up.left.and.arrow.down.right", label: "Maximize") { maximize() }
            barButton("minus", label: "Minimize") { spatial.minimize(app) }
            if app != .launcher { barButton("xmark", label: "Close") { spatial.close(app) } }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .gesture(dragGesture)
        .handTarget(onDrag: { _, translation, _ in
            let base = handBase ?? CGSize(width: spatial.geometry(for: app, in: bounds).x, height: spatial.geometry(for: app, in: bounds).y)
            handBase = base
            var frame = spatial.geometry(for: app, in: bounds)
            frame.x = base.width + translation.width
            frame.y = base.height + translation.height
            spatial.setGeometry(frame, for: app, in: bounds)
        }, onDragEnd: { handBase = nil })
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($dragTranslation) { value, state, _ in state = value.translation }
            .onEnded { value in
                var frame = spatial.geometry(for: app, in: bounds)
                frame.x += value.translation.width
                frame.y += value.translation.height
                spatial.setGeometry(frame, for: app, in: bounds)
                Haptics.tap()
            }
    }

    private var resizeHandle: some View {
        HStack {
            Spacer()
            Image(systemName: "arrow.down.right.and.arrow.up.left")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 38, height: 30)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .updating($resizeTranslation) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            var frame = spatial.geometry(for: app, in: bounds)
                            frame.width += value.translation.width
                            frame.height += value.translation.height
                            spatial.setGeometry(frame, for: app, in: bounds)
                            Haptics.tap()
                        }
                )
        }
        .padding(.trailing, 5)
        .padding(.bottom, 2)
    }

    private func maximize() {
        var frame = spatial.geometry(for: app, in: bounds)
        if frame.width < bounds.width * 0.92 || frame.height < bounds.height * 0.88 {
            frame = .init(x: 0, y: 0, width: max(260, bounds.width - 12), height: max(220, bounds.height - 12))
        } else {
            frame = .initial(in: bounds)
        }
        spatial.setGeometry(frame, for: app, in: bounds)
        spatial.activate(app)
    }

    private func barButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            withAnimation(.spring(duration: 0.3), action)
        } label: {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 30).background(.white.opacity(0.12), in: Circle())
        }
        .buttonStyle(SpatialPressStyle())
        .accessibilityLabel(label)
        .handTap(action)
    }
}

struct SpatialPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.9 : 1)
            .brightness(configuration.isPressed ? 0.15 : 0)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

extension View {
    func spatialWindow(_ app: SpatialAppID, bounds: CGSize) -> some View {
        modifier(GlassWindowModifier(app: app, bounds: bounds))
    }
}
