// The controls card names the gestures the renderer answers to, and
// the Overview button.

package org.openworldformat.worldwalk

import org.junit.Assert.assertEquals
import org.junit.Test

class ControlsCardTest {
    @Test
    fun namesDragPinchAndOverview() {
        val lines = controlsCardLines().toMap()
        assertEquals("orbit", lines["Drag"])
        assertEquals("zoom", lines["Pinch"])
        assertEquals(true, lines["Overview"]?.contains("whole world"))
        assertEquals(3, lines.size)
    }
}
