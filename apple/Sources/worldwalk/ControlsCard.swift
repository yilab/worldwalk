// The controls card: a small card over the world view that names the
// free camera's gestures for this platform and input, and the Overview
// button. Shown once per device, the first time a world opens in the
// free camera; reopened from Controls (the toolbar's overflow on iPhone
// and iPad, the Help menu on a Mac). Whether it has been shown is the
// viewer's own preference, kept on the device, never in a package.

import SwiftUI
#if os(iOS)
import GameController
#endif

#if !os(visionOS)
struct ControlsCard: View {
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Controls").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(Self.lines(), id: \.gesture) { line in
                    GridRow {
                        Text(line.gesture).fontWeight(.medium)
                        Text(line.action).foregroundStyle(.secondary)
                    }
                }
            }
            .font(.callout)
            HStack {
                Spacer()
                Button("Got it", action: onClose)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(maxWidth: 360)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(radius: 8)
        .padding()
    }

    struct Line {
        let gesture: String
        let action: String
    }

    /// The lines for this platform and input.
    static func lines() -> [Line] {
        #if os(macOS)
        return [
            Line(gesture: "Drag", action: "orbit"),
            Line(gesture: "Shift-drag or right-drag", action: "pan"),
            Line(gesture: "Two-finger drag (trackpad)", action: "pan"),
            Line(gesture: "Scroll wheel or pinch", action: "zoom"),
            Line(gesture: "Overview", action: "frame the whole world; again to go back"),
        ]
        #else
        var lines = [
            Line(gesture: "One finger", action: "orbit"),
            Line(gesture: "Two fingers", action: "pan"),
            Line(gesture: "Pinch", action: "zoom"),
        ]
        if UIDevice.current.userInterfaceIdiom == .pad, !GCMouse.mice().isEmpty {
            // A pointer is connected: its forms too.
            lines += [
                Line(gesture: "Drag (pointer)", action: "orbit"),
                Line(gesture: "Shift-drag or two-finger scroll", action: "pan"),
                Line(gesture: "Scroll wheel", action: "zoom"),
            ]
        }
        lines.append(Line(gesture: "Overview", action: "frame the whole world; again to go back"))
        return lines
        #endif
    }
}
#endif

/// Controls, from the Help menu or the toolbar: open the card again.
extension Notification.Name {
    static let worldwalkControls = Notification.Name("worldwalk.controls")
}
