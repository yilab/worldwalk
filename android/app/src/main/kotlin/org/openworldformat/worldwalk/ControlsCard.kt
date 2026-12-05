// The controls card: a small card over the world view that names the
// camera's gestures and the Overview button. Shown once per device,
// the first time a world opens; reopened from the Controls button.
// Whether it has been shown is the viewer's own preference, kept in
// the app's SharedPreferences, never in a package.

package org.openworldformat.worldwalk

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

/** The card's lines: a gesture and what it does. */
fun controlsCardLines(): List<Pair<String, String>> = listOf(
    "Drag" to "orbit",
    "Pinch" to "zoom",
    "Overview" to "frame the whole world; again to go back",
)

/** The preference that records the card was shown on this device. */
const val CONTROLS_PREFS = "worldwalk"
const val CONTROLS_SHOWN_KEY = "controlsCardShown"

@Composable
fun ControlsCard(onClose: () -> Unit, modifier: Modifier = Modifier) {
    Card(modifier = modifier.padding(16.dp).widthIn(max = 360.dp)) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("Controls", style = MaterialTheme.typography.titleMedium)
            for ((gesture, action) in controlsCardLines()) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(gesture, fontWeight = FontWeight.Medium)
                    Text(action, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                TextButton(onClick = onClose) { Text("Got it") }
            }
        }
    }
}
