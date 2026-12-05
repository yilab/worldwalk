// The free camera's arithmetic: a target point, a direction to look
// from (yaw and pitch) and a distance. Pure math on simd, nothing from
// RealityKit, so it can be tested on its own. The pose is the viewer's
// own: nothing here reads or writes the format.

import Foundation
import simd

struct OrbitCamera: Equatable, Sendable {
    /// The point the camera looks at and orbits.
    var target: SIMD3<Float>
    /// Rotation about the world's up axis, radians; 0 looks down −Z
    /// from the +Z side.
    var yaw: Float
    /// Elevation above the target's horizon, radians; positive looks
    /// down from above.
    var pitch: Float
    /// From the target to the eye, metres.
    var distance: Float

    static let pitchLimit: Float = 1.55          // just short of straight up or down
    static let distanceRange: ClosedRange<Float> = 0.05...100_000

    init(target: SIMD3<Float>, yaw: Float, pitch: Float, distance: Float) {
        self.target = target
        self.yaw = yaw
        self.pitch = min(max(pitch, -Self.pitchLimit), Self.pitchLimit)
        self.distance = Self.clampDistance(distance)
    }

    /// The camera at `eye`, looking at `target`.
    init(eye: SIMD3<Float>, target: SIMD3<Float>) {
        let offset = eye - target
        let length = simd_length(offset)
        guard length > 1e-6 else {
            self.init(target: target, yaw: 0, pitch: 0, distance: Self.distanceRange.lowerBound)
            return
        }
        let yaw = atan2(offset.x, offset.z)
        let pitch = asin(max(-1, min(1, offset.y / length)))
        self.init(target: target, yaw: yaw, pitch: pitch, distance: length)
    }

    /// Where the camera stands.
    var eye: SIMD3<Float> { target + distance * Self.direction(yaw: yaw, pitch: pitch) }

    /// The camera's screen-right and screen-up directions in the world.
    var right: SIMD3<Float> { SIMD3(cos(yaw), 0, -sin(yaw)) }
    var up: SIMD3<Float> { simd_normalize(simd_cross(right, target - eye)) }

    /// Turn about the target: `dx` and `dy` in radians (drag right to
    /// swing the camera left round the world, drag down to rise).
    mutating func orbit(dx: Float, dy: Float) {
        yaw -= dx
        pitch = min(max(pitch + dy, -Self.pitchLimit), Self.pitchLimit)
    }

    /// Move closer (`factor` > 1) or farther (`factor` < 1), within
    /// the distance range.
    mutating func zoom(by factor: Float) {
        guard factor.isFinite, factor > 0 else { return }
        distance = Self.clampDistance(distance / factor)
    }

    /// Slide the target (and the eye with it) across the view: `dx`
    /// and `dy` are the drag in points, `viewHeight` the view's height
    /// in points, `fovDegrees` its vertical field of view — so the
    /// world under the pointer stays under it at the target's depth.
    mutating func pan(dx: Float, dy: Float, viewHeight: Float, fovDegrees: Float) {
        guard viewHeight > 0 else { return }
        let visible = 2 * distance * tan(fovDegrees * .pi / 360)
        let perPoint = visible / viewHeight
        target += (-dx * right + dy * up) * perPoint
    }

    // MARK: - Framing

    /// The fixed overview angle: a three-quarter view from above.
    static let overviewYaw: Float = .pi / 4
    static let overviewPitch: Float = .pi / 6

    /// The camera that fits a box in the view: centred on the box, at
    /// the given angle, far enough that the box's bounding sphere fits
    /// both the vertical and the horizontal field of view.
    static func framing(
        min lower: SIMD3<Float>, max upper: SIMD3<Float>,
        fovDegrees: Float, aspect: Float,
        yaw: Float = overviewYaw, pitch: Float = overviewPitch
    ) -> OrbitCamera {
        let center = (lower + upper) / 2
        let radius = max(simd_length(upper - lower) / 2, 0.5)
        let halfV = fovDegrees * .pi / 360
        let halfH = atan(tan(halfV) * max(aspect, 0.01))
        let half = min(halfV, halfH)
        let distance = radius / sin(max(half, 0.01)) * 1.05
        return OrbitCamera(target: center, yaw: yaw, pitch: pitch, distance: distance)
    }

    // MARK: -

    private static func direction(yaw: Float, pitch: Float) -> SIMD3<Float> {
        SIMD3(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
    }

    private static func clampDistance(_ d: Float) -> Float {
        guard d.isFinite else { return distanceRange.upperBound }
        return min(max(d, distanceRange.lowerBound), distanceRange.upperBound)
    }
}
