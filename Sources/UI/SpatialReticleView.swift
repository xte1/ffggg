import SwiftUI

/// A pointer that drifts with device tilt and jumps to the last tapped point.
struct SpatialReticleView: View {
    @Environment(MotionEngine.self) private var motion
    @Environment(HandInputController.self) private var hand
    let focusPoint: CGPoint?
    let pulseID: UUID

    init(focusPoint: CGPoint?, pulseID: UUID) {
        self.focusPoint = focusPoint
        self.pulseID = pulseID
    }

    var body: some View {
        GeometryReader { proxy in
            let resting = CGPoint(x: proxy.size.width / 2 + motion.rollOffset * proxy.size.width * 0.35,
                                  y: proxy.size.height / 2 + motion.pitchOffset * proxy.size.height * 0.25)
            let isFocused = focusPoint != nil || hand.isPinching

            // This view ignores the safe area, so its coordinates match the screen.
            if let hover = hand.hoverFrame {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.yellow, lineWidth: 3)
                    .frame(width: hover.width + 6, height: hover.height + 6)
                    .position(x: hover.midX, y: hover.midY)
            }

            ZStack {
                Circle()
                    .trim(from: 0, to: hand.dwellProgress)
                    .stroke(Color.yellow, lineWidth: 5)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 46, height: 46)
                Circle()
                    .stroke(.white.opacity(isFocused ? 0.95 : 0.5), lineWidth: 1.5)
                    .frame(width: isFocused ? 38 : 24, height: isFocused ? 38 : 24)
                Circle()
                    .fill(hand.isPinching ? Color.green : Color.white.opacity(0.85))
                    .frame(width: hand.isPinching ? 18 : 6, height: hand.isPinching ? 18 : 6)
            }
            .shadow(color: .cyan.opacity(0.8), radius: isFocused ? 10 : 4)
            .position(hand.cursor ?? focusPoint ?? resting)
            .animation(.spring(duration: 0.3), value: pulseID)
            .animation(hand.cursor == nil ? .spring(duration: 0.3) : nil, value: isFocused)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
