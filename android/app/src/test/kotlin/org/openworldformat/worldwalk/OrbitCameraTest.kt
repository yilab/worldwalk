// The orbit camera's arithmetic: orbit, zoom limits, framing a box.

package org.openworldformat.worldwalk

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.openworldformat.Vec3
import kotlin.math.atan
import kotlin.math.sqrt

class OrbitCameraTest {
    private val eps = 1e-9

    @Test
    fun theEyeSitsAtTheDistanceFromTheTarget() {
        val camera = OrbitCamera(Vec3(1.0, 2.0, 3.0), yaw = 0.7, pitch = 0.3, distance = 5.0)
        val d = camera.eye - camera.target
        assertEquals(5.0, sqrt(dot(d, d)), eps)
    }

    @Test
    fun yawZeroLooksFromPlusZ() {
        val eye = OrbitCamera(Vec3(0.0, 0.0, 0.0), 0.0, 0.0, 4.0).eye
        assertEquals(0.0, eye.x, eps)
        assertEquals(0.0, eye.y, eps)
        assertEquals(4.0, eye.z, eps)
    }

    @Test
    fun orbitClampsPitchAndKeepsTheTarget() {
        val start = OrbitCamera.DEFAULT
        val turned = start.orbit(dYaw = 0.5, dPitch = 10.0)
        assertEquals(OrbitCamera.PITCH_LIMIT, turned.pitch, eps)
        assertEquals(start.yaw + 0.5, turned.yaw, eps)
        assertEquals(start.target, turned.target)
        assertEquals(-OrbitCamera.PITCH_LIMIT, start.orbit(0.0, -10.0).pitch, eps)
    }

    @Test
    fun zoomDividesTheDistanceWithinItsRange() {
        val start = OrbitCamera(Vec3(0.0, 0.0, 0.0), 0.0, 0.0, 10.0)
        assertEquals(5.0, start.zoom(2.0).distance, eps)
        assertEquals(OrbitCamera.MIN_DISTANCE, start.zoom(1e9).distance, eps)
        assertEquals(OrbitCamera.MAX_DISTANCE, start.zoom(1e-9).distance, eps)
        assertEquals(start, start.zoom(0.0))
        assertEquals(start, start.zoom(Double.NaN))
    }

    @Test
    fun framingCentresTheBoxAndFitsItsSphere() {
        val lo = Vec3(-2.0, 0.0, -4.0)
        val hi = Vec3(6.0, 2.0, 0.0)
        val tanHalf = 0.5 / FOCAL_PER_HEIGHT
        val wide = OrbitCamera.framing(lo, hi, tanHalfVertical = tanHalf, aspect = 2.0)
        assertEquals(Vec3(2.0, 1.0, -2.0), wide.target)
        assertEquals(OrbitCamera.OVERVIEW_YAW, wide.yaw, eps)
        assertEquals(OrbitCamera.OVERVIEW_PITCH, wide.pitch, eps)
        // The sphere around the box fits the narrower half-angle.
        val radius = sqrt(8.0 * 8.0 + 2.0 * 2.0 + 4.0 * 4.0) / 2
        val sinHalf = kotlin.math.sin(atan(tanHalf))
        assertTrue(radius / wide.distance <= sinHalf + eps)
        // A tall view is limited by its width, so it stands farther back.
        val tall = OrbitCamera.framing(lo, hi, tanHalfVertical = tanHalf, aspect = 0.5)
        assertTrue(tall.distance > wide.distance)
    }

    @Test
    fun aPointFramesAtTheSmallestRadius() {
        val p = Vec3(3.0, 3.0, 3.0)
        val framed = OrbitCamera.framing(p, p, tanHalfVertical = 0.5, aspect = 1.0)
        assertEquals(p, framed.target)
        assertTrue(framed.distance > 0.5)
    }

    @Test
    fun boundsOfPoints() {
        assertNull(boundsOf(emptySequence()))
        val (lo, hi) = boundsOf(
            sequenceOf(Vec3(1.0, -1.0, 2.0), Vec3(-3.0, 4.0, 0.0), Vec3(0.0, 0.0, 5.0)),
        )!!
        assertEquals(Vec3(-3.0, -1.0, 0.0), lo)
        assertEquals(Vec3(1.0, 4.0, 5.0), hi)
    }
}
