import CoreMotion
import Foundation
import Observation
import UIKit

/// Publishes smoothed device tilt, normalised to -1...1 around a reference attitude.
@Observable
final class MotionEngine {
    private(set) var pitchOffset: CGFloat = 0
    private(set) var rollOffset: CGFloat = 0

    @ObservationIgnored var orientation: UIInterfaceOrientation = .portrait
    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var referenceAttitude: CMAttitude?

    /// Tilt in radians that maps to a full offset of 1.
    @ObservationIgnored private let fullTilt = 0.5
    @ObservationIgnored private let smoothing: CGFloat = 0.12

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.process(motion.attitude)
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        referenceAttitude = nil
        pitchOffset = 0
        rollOffset = 0
    }

    /// Makes the current phone angle the neutral position.
    func recenter() {
        referenceAttitude = manager.deviceMotion?.attitude.copy() as? CMAttitude
        pitchOffset = 0
        rollOffset = 0
    }

    private func process(_ attitude: CMAttitude) {
        guard let reference = referenceAttitude else {
            referenceAttitude = attitude.copy() as? CMAttitude
            return
        }
        guard let relative = attitude.copy() as? CMAttitude else { return }
        relative.multiply(byInverseOf: reference)

        // Swap the device axes so tilt follows the screen in landscape.
        let horizontal: Double
        let vertical: Double
        switch orientation {
        case .landscapeRight: (horizontal, vertical) = (relative.pitch, -relative.roll)
        case .landscapeLeft: (horizontal, vertical) = (-relative.pitch, relative.roll)
        default: (horizontal, vertical) = (relative.roll, relative.pitch)
        }
        let targetPitch = CGFloat(max(-1, min(1, vertical / fullTilt)))
        let targetRoll = CGFloat(max(-1, min(1, horizontal / fullTilt)))
        let nextPitch = pitchOffset + (targetPitch - pitchOffset) * smoothing
        let nextRoll = rollOffset + (targetRoll - rollOffset) * smoothing

        // Skip imperceptible changes so a resting phone does not redraw the UI.
        if abs(nextPitch - pitchOffset) > 0.0005 { pitchOffset = nextPitch }
        if abs(nextRoll - rollOffset) > 0.0005 { rollOffset = nextRoll }
    }
}
