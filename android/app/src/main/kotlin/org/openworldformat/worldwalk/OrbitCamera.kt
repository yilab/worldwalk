// The orbit camera's arithmetic: a target point, a direction to look
// from (yaw and pitch) and a distance. Pure math, no Compose, so it is
// unit-tested on its own. The pose is the viewer's own: nothing here
// reads or writes the format.

package org.openworldformat.worldwalk

import org.openworldformat.Vec3
import kotlin.math.atan
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

data class OrbitCamera(
    /** The point the camera looks at and orbits. */
    val target: Vec3,
    /** Rotation about the world's up axis, radians. */
    val yaw: Double,
    /** Elevation above the target's horizon, radians; positive looks down. */
    val pitch: Double,
    /** From the target to the eye. */
    val distance: Double,
) {
    /** Where the camera stands. */
    val eye: Vec3
        get() = target + Vec3(
            distance * cos(pitch) * sin(yaw),
            distance * sin(pitch),
            distance * cos(pitch) * cos(yaw),
        )

    /** Turn about the target, in radians. */
    fun orbit(dYaw: Double, dPitch: Double): OrbitCamera =
        copy(yaw = yaw + dYaw, pitch = (pitch + dPitch).coerceIn(-PITCH_LIMIT, PITCH_LIMIT))

    /** Closer for `factor` > 1, farther for `factor` < 1, within range. */
    fun zoom(factor: Double): OrbitCamera {
        if (!factor.isFinite() || factor <= 0.0) return this
        return copy(distance = (distance / factor).coerceIn(MIN_DISTANCE, MAX_DISTANCE))
    }

    companion object {
        const val PITCH_LIMIT = 1.4
        const val MIN_DISTANCE = 0.5
        const val MAX_DISTANCE = 10_000.0

        /** The fixed overview angle: a three-quarter view from above. */
        const val OVERVIEW_YAW = Math.PI / 4
        const val OVERVIEW_PITCH = Math.PI / 6

        /** Where the viewer starts before anything is framed. */
        val DEFAULT = OrbitCamera(Vec3(0.0, 1.0, 0.0), yaw = 0.6, pitch = 0.5, distance = 26.0)

        /**
         * The camera that fits a box in the view: centred on the box, at
         * the overview angle, far enough that the box's bounding sphere
         * fits both the vertical and the horizontal field of view.
         * `tanHalfVertical` is the tangent of half the vertical field of
         * view; `aspect` is width over height.
         */
        fun framing(
            lo: Vec3,
            hi: Vec3,
            tanHalfVertical: Double,
            aspect: Double,
            yaw: Double = OVERVIEW_YAW,
            pitch: Double = OVERVIEW_PITCH,
        ): OrbitCamera {
            val center = (lo + hi) * 0.5
            val diagonal = hi - lo
            val radius = max(sqrt(dot(diagonal, diagonal)) / 2, 0.5)
            val halfV = atan(tanHalfVertical)
            val halfH = atan(tanHalfVertical * max(aspect, 0.01))
            val half = max(min(halfV, halfH), 0.01)
            val distance = (radius / sin(half) * 1.05).coerceIn(MIN_DISTANCE, MAX_DISTANCE)
            return OrbitCamera(center, yaw, pitch, distance)
        }
    }
}

/** The axis-aligned box around a set of points, or null for none. */
fun boundsOf(points: Sequence<Vec3>): Pair<Vec3, Vec3>? {
    var lo: Vec3? = null
    var hi: Vec3? = null
    for (p in points) {
        lo = lo?.let { Vec3(min(it.x, p.x), min(it.y, p.y), min(it.z, p.z)) } ?: p
        hi = hi?.let { Vec3(max(it.x, p.x), max(it.y, p.y), max(it.z, p.z)) } ?: p
    }
    return if (lo != null && hi != null) lo to hi else null
}
