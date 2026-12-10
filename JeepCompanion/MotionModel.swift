import Foundation
import CoreMotion

/// Pitch and roll of the Jeep from the phone's motion sensors (no OBD-II involved).
/// Works with the phone mounted upright (portrait or landscape) facing the driver, or lying flat.
/// "Calibrate" on level ground stores the mount position and zeroes the readings.
@MainActor
final class MotionModel: ObservableObject {
    /// Positive = nose up.
    @Published private(set) var pitch: Double = 0
    /// Positive = right (passenger) side down.
    @Published private(set) var roll: Double = 0
    @Published private(set) var isCalibrated: Bool
    /// Which way the Jeep is pointing, degrees from magnetic north (0 = N, 90 = E). Nil if unavailable.
    @Published private(set) var heading: Double?
    let isAvailable: Bool

    private let manager = CMMotionManager()
    private var reference: (x: Double, y: Double, z: Double)?
    private var lastGravity: (x: Double, y: Double, z: Double) = (0, -1, 0)
    private var offsetPitch: Double
    private var offsetRoll: Double

    init() {
        isAvailable = manager.isDeviceMotionAvailable
        let d = UserDefaults.standard
        if let r = d.array(forKey: "motionReference") as? [Double], r.count == 3 {
            reference = (r[0], r[1], r[2])
        }
        offsetPitch = d.double(forKey: "motionOffsetPitch")
        offsetRoll = d.double(forKey: "motionOffsetRoll")
        isCalibrated = d.bool(forKey: "motionCalibrated")
    }

    func start() {
        guard isAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 20
        manager.showsDeviceMovementDisplay = true
        let frames = CMMotionManager.availableAttitudeReferenceFrames()
        let handler: CMDeviceMotionHandler = { [weak self] motion, _ in
            guard let motion else { return }
            let g = motion.gravity
            let m = motion.attitude.rotationMatrix
            let hasNorth = frames.contains(.xMagneticNorthZVertical)
            MainActor.assumeIsolated {
                self?.update(x: g.x, y: g.y, z: g.z)
                if hasNorth { self?.updateHeading(m) }
            }
        }
        if frames.contains(.xMagneticNorthZVertical) {
            manager.startDeviceMotionUpdates(using: .xMagneticNorthZVertical, to: .main, withHandler: handler)
        } else {
            manager.startDeviceMotionUpdates(to: .main, withHandler: handler)
        }
    }

    func stop() { manager.stopDeviceMotionUpdates() }

    /// Park on flat ground, then call this.
    func calibrate() {
        guard let g = manager.deviceMotion?.gravity else { return }
        reference = (g.x, g.y, g.z)
        offsetPitch = 0
        offsetRoll = 0
        let raw = angles(x: g.x, y: g.y, z: g.z)
        offsetPitch = raw.pitch
        offsetRoll = raw.roll
        let d = UserDefaults.standard
        d.set([g.x, g.y, g.z], forKey: "motionReference")
        d.set(offsetPitch, forKey: "motionOffsetPitch")
        d.set(offsetRoll, forKey: "motionOffsetRoll")
        d.set(true, forKey: "motionCalibrated")
        isCalibrated = true
    }

    private func update(x: Double, y: Double, z: Double) {
        lastGravity = (x, y, z)
        let a = angles(x: x, y: y, z: z)
        // Light smoothing so the numbers don't jitter on a running engine.
        pitch = pitch * 0.8 + (a.pitch - offsetPitch) * 0.2
        roll = roll * 0.8 + (a.roll - offsetRoll) * 0.2
    }

    /// Heading of the Jeep's nose. When the phone stands upright facing the driver, the back of the
    /// phone points forward (-z). When it lies flat, the top of the phone points forward (+y).
    /// Each row of the rotation matrix is one phone axis expressed in the north/west/up frame.
    private func updateHeading(_ m: CMRotationMatrix) {
        let ref = reference ?? lastGravity
        let flat = abs(ref.z) >= abs(ref.x) && abs(ref.z) >= abs(ref.y)
        let forward: (north: Double, west: Double) = flat ? (m.m21, m.m22) : (-m.m31, -m.m32)
        guard hypot(forward.north, forward.west) > 0.2 else { return }   // pointing nearly straight up/down
        var deg = atan2(-forward.west, forward.north) * 180 / .pi
        if deg < 0 { deg += 360 }
        if let old = heading {
            // Smooth across the 359° → 0° wrap.
            var diff = deg - old
            if diff > 180 { diff -= 360 }
            if diff < -180 { diff += 360 }
            var next = old + diff * 0.15
            if next < 0 { next += 360 }
            if next >= 360 { next -= 360 }
            heading = next
        } else {
            heading = deg
        }
    }

    /// Raw angles in degrees for how the phone is mounted (decided from the calibration reading,
    /// or from the current reading before calibration).
    private func angles(x: Double, y: Double, z: Double) -> (pitch: Double, roll: Double) {
        let ref = reference ?? (x, y, z)
        let deg = 180 / Double.pi
        if abs(ref.z) >= abs(ref.x) && abs(ref.z) >= abs(ref.y) {
            // Flat, screen up, top of phone toward the front of the Jeep.
            return (atan2(-y, -z) * deg, atan2(x, -z) * deg)
        } else if abs(ref.y) >= abs(ref.x) {
            // Portrait, upright, screen facing the driver.
            return (atan2(z, -y) * deg, atan2(x, -y) * deg)
        } else if ref.x < 0 {
            // Landscape with the phone's right edge up.
            return (atan2(z, -x) * deg, atan2(-y, -x) * deg)
        } else {
            // Landscape with the phone's left edge up.
            return (atan2(z, x) * deg, atan2(y, x) * deg)
        }
    }
}
