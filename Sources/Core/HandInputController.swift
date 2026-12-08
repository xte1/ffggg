import Observation
import SwiftUI
import UIKit

/// One Euro filter: steady when the hand rests, responsive when it moves.
private struct OneEuroFilter {
    private var value: CGPoint?
    private var velocity = CGPoint.zero
    private var time: TimeInterval = 0

    mutating func filter(_ point: CGPoint, at now: TimeInterval) -> CGPoint {
        guard let previous = value else {
            value = point
            time = now
            return point
        }
        let step = CGFloat(max(1.0 / 120.0, min(0.2, now - time)))
        time = now

        func alpha(_ cutoff: CGFloat) -> CGFloat {
            1 / (1 + 1 / (2 * .pi * cutoff * step))
        }
        let a = alpha(1)
        velocity.x += a * ((point.x - previous.x) / step - velocity.x)
        velocity.y += a * ((point.y - previous.y) / step - velocity.y)
        let b = alpha(0.9 + 0.012 * hypot(velocity.x, velocity.y))
        let next = CGPoint(x: previous.x + b * (point.x - previous.x),
                           y: previous.y + b * (point.y - previous.y))
        value = next
        return next
    }

    mutating func reset() {
        value = nil
        velocity = .zero
    }
}

/// Turns hand samples into a cursor, taps, drags and scrolling.
@MainActor
@Observable
final class HandInputController {
    private(set) var cursor: CGPoint?
    private(set) var isPinching = false
    /// Frame of the control that a pinch would press right now.
    private(set) var hoverFrame: CGRect?
    private(set) var dwellProgress: Double = 0

    @ObservationIgnored var viewport: CGSize = .zero
    @ObservationIgnored var minimumLayer: () -> Int = { 0 }
    /// How far the cursor travels compared with the hand.
    @ObservationIgnored var reach: CGFloat = 1.3
    /// Larger values make a pinch easier to trigger.
    @ObservationIgnored var pinchThreshold: CGFloat = 0.38
    @ObservationIgnored var dwellEnabled = true
    @ObservationIgnored let registry = HandTargetRegistry()

    @ObservationIgnored private var filter = OneEuroFilter()
    @ObservationIgnored private var hovered: HandTargetEntry?
    @ObservationIgnored private var pinchStart: CGPoint = .zero
    @ObservationIgnored private var lastPoint: CGPoint = .zero
    @ObservationIgnored private var target: HandTargetEntry?
    @ObservationIgnored private weak var scrollView: UIScrollView?
    @ObservationIgnored private var isDragging = false
    @ObservationIgnored private var closedFrames = 0
    @ObservationIgnored private var openFrames = 0
    @ObservationIgnored private var missedFrames = 0
    @ObservationIgnored private var dwellAnchor: CGPoint = .zero
    @ObservationIgnored private var dwellStart: TimeInterval = 0
    @ObservationIgnored private var dwellFired = false

    private let dragThreshold: CGFloat = 40
    private let dwellDuration: TimeInterval = 1.1

    func process(_ sample: HandSample?) {
        guard let sample, viewport.width > 0 else {
            missedFrames += 1
            if missedFrames > 12 { reset() }
            return
        }
        missedFrames = 0

        let now = ProcessInfo.processInfo.systemUptime
        let point = filter.filter(screenPoint(sample), at: now)
        cursor = point

        // Different on and off thresholds stop the pinch from flickering.
        if !isPinching {
            // Fingers closing shift the aim, so hold the current choice while they do.
            let isClosing = sample.pinchRatio < pinchThreshold * 1.7
            let movedAway = hypot(point.x - dwellAnchor.x, point.y - dwellAnchor.y) > 45
            if !isClosing || hovered == nil || movedAway {
                updateHover(at: point, now: now)
            }
            closedFrames = sample.pinchRatio < pinchThreshold ? closedFrames + 1 : 0
            if closedFrames >= 2 {
                beginPinch(at: point)
            } else if !isClosing {
                updateDwell(now: now)
            }
        } else {
            openFrames = sample.pinchRatio > pinchThreshold * 1.5 ? openFrames + 1 : 0
            if openFrames >= 2 {
                endPinch()
            } else if openFrames == 0 {
                movePinch(to: point)
            }
        }
    }

    func reset() {
        if isDragging { target?.onDragEnd?() }
        cursor = nil
        isPinching = false
        isDragging = false
        target = nil
        scrollView = nil
        hovered = nil
        hoverFrame = nil
        dwellProgress = 0
        closedFrames = 0
        openFrames = 0
        filter.reset()
    }

    private func updateHover(at point: CGPoint, now: TimeInterval) {
        let found = registry.target(at: point, minimumLayer: minimumLayer(), current: hovered)
        if found !== hovered {
            hovered = found
            dwellAnchor = point
            dwellStart = now
            dwellFired = false
            dwellProgress = 0
        }
        // Only outline real controls, not backgrounds or whole pages.
        if let found, found.onTap != nil, found.isSmall {
            if hoverFrame != found.visibleFrame { hoverFrame = found.visibleFrame }
        } else {
            hoverFrame = nil
        }
    }

    /// Resting on a control presses it, with no pinch needed.
    private func updateDwell(now: TimeInterval) {
        guard dwellEnabled, !dwellFired, hoverFrame != nil, let hovered, let cursor else {
            if dwellProgress != 0 { dwellProgress = 0 }
            return
        }
        if hypot(cursor.x - dwellAnchor.x, cursor.y - dwellAnchor.y) > 22 {
            dwellAnchor = cursor
            dwellStart = now
        }
        dwellProgress = min(1, (now - dwellStart) / dwellDuration)
        if dwellProgress >= 1 {
            dwellFired = true
            dwellProgress = 0
            Haptics.heavy()
            withAnimation(.spring(duration: 0.35)) {
                hovered.onTap?(cursor, hovered.frame)
            }
        }
    }

    /// Maps image coordinates onto the aspect-filled camera preview.
    private func screenPoint(_ sample: HandSample) -> CGPoint {
        let x = (sample.thumbTip.x + sample.indexTip.x) / 2
        let y = 1 - (sample.thumbTip.y + sample.indexTip.y) / 2
        let scale = max(viewport.width / sample.imageSize.width, viewport.height / sample.imageSize.height)
        let width = sample.imageSize.width * scale
        let height = sample.imageSize.height * scale
        let mapped = CGPoint(x: x * width - (width - viewport.width) / 2,
                             y: y * height - (height - viewport.height) / 2)
        // Amplify around the centre so the edges are reachable with the hand in frame.
        let centre = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        return CGPoint(x: min(viewport.width, max(0, centre.x + (mapped.x - centre.x) * reach)),
                       y: min(viewport.height, max(0, centre.y + (mapped.y - centre.y) * reach)))
    }

    private func beginPinch(at point: CGPoint) {
        isPinching = true
        isDragging = false
        openFrames = 0
        dwellProgress = 0
        pinchStart = point
        lastPoint = point
        target = hovered ?? registry.target(at: point, minimumLayer: minimumLayer())
        scrollView = findScrollView(at: point)
        Haptics.tap()
    }

    private func movePinch(to point: CGPoint) {
        let translation = CGSize(width: point.x - pinchStart.x, height: point.y - pinchStart.y)
        if !isDragging && hypot(translation.width, translation.height) > dragThreshold {
            isDragging = true
        }
        guard isDragging else { return }

        if let target, let onDrag = target.onDrag {
            onDrag(point, translation, target.frame)
        } else if let scrollView {
            let inset = scrollView.adjustedContentInset
            let maximum = max(-inset.top, scrollView.contentSize.height - scrollView.bounds.height + inset.bottom)
            let next = scrollView.contentOffset.y - (point.y - lastPoint.y)
            scrollView.contentOffset.y = min(maximum, max(-inset.top, next))
        }
        lastPoint = point
    }

    private func endPinch() {
        if isDragging {
            target?.onDragEnd?()
        } else if let target {
            // Use the pinch start: fingers drift while they open.
            withAnimation(.spring(duration: 0.35)) {
                target.onTap?(pinchStart, target.frame)
            }
        }
        isPinching = false
        isDragging = false
        target = nil
        scrollView = nil
        hovered = nil
        closedFrames = 0
    }

    private func findScrollView(at point: CGPoint) -> UIScrollView? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        var view = window?.hitTest(point, with: nil)
        while let current = view {
            if let scroll = current as? UIScrollView { return scroll }
            view = current.superview
        }
        return nil
    }
}
