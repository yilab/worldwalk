// The free camera: a perspective camera the app owns and poses, and
// the gestures that move it — orbit, zoom and pan about a target point.
// Its pose is the viewer's own state: it is never written into the
// package, and nothing about it is remembered on disk.
//
// visionOS keeps its own system camera (the person's head is the
// camera), so all of this is for macOS, iOS and iPadOS.

import SwiftUI
import RealityKit
import OpenWorldFormat
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

@MainActor
@Observable
final class CameraRig {
    /// The free camera's pose, or nil until the scene is built and a
    /// starting pose is chosen.
    var pose: OrbitCamera?

    /// The pose from before the overview, while the overview shows.
    var beforeOverview: OrbitCamera?
    var isOverview: Bool { beforeOverview != nil }

    /// The controls card is showing (ControlsCard); the first gesture
    /// closes it.
    var showingControls = false

    /// The scene on screen and the size it is drawn at, for framing
    /// and panning — the renderer's own state, not observed.
    @ObservationIgnored weak var root: Entity?
    @ObservationIgnored private(set) var viewSize: CGSize = .zero
    private var aspect: Float {
        viewSize.height > 0 ? Float(viewSize.width / viewSize.height) : 0
    }

    /// The world view's drawn size (the RealityView's own, safe areas
    /// included); a pending start pose is placed once it is known.
    func setViewSize(_ size: CGSize) {
        viewSize = size
        placePendingStart()
    }

    /// The free camera's vertical field of view.
    static let fovDegrees: Float = 60
    /// Radians of orbit per point of drag.
    static let orbitPerPoint: Float = 0.008

    /// A new world: forget the old pose, so the next scene starts where
    /// its own camera says.
    func reset() {
        pose = nil
        beforeOverview = nil
    }

    /// Frame everything drawn from the fixed three-quarter angle above;
    /// pressed again, back to the view from before the overview.
    func toggleOverview() {
        if let back = beforeOverview {
            pose = back
            beforeOverview = nil
            return
        }
        guard let root else { return }
        beforeOverview = pose
        pose = Self.framed(root.visualBounds(relativeTo: nil), aspect: aspect)
    }

    /// The starting pose, once per world: the manifest camera's
    /// position and look-at point when it gives both, otherwise the
    /// whole drawn world framed (`OrbitCamera.framing`).
    /// The scene is built before the view has a size, so the pose is
    /// placed at the first sync that knows the view's aspect.
    func placeStart(camera: CameraDef?) {
        guard pose == nil else { return }
        startCamera = camera
        startPending = true
        placePendingStart()
    }

    @ObservationIgnored private var startPending = false
    @ObservationIgnored private var startCamera: CameraDef?

    private func placePendingStart() {
        guard startPending, pose == nil, aspect > 0, let root else { return }
        startPending = false
        if let p = startCamera?.position, p.count >= 3,
           let l = startCamera?.lookAt, l.count >= 3 {
            pose = OrbitCamera(
                eye: SIMD3(Float(p[0]), Float(p[1]), Float(p[2])),
                target: SIMD3(Float(l[0]), Float(l[1]), Float(l[2])))
        } else {
            pose = Self.framed(root.visualBounds(relativeTo: nil), aspect: aspect)
        }
    }

    /// The camera that fits what RealityKit draws — the renderer's
    /// own geometry, not a format rule.
    static func framed(_ bounds: BoundingBox, aspect: Float) -> OrbitCamera {
        guard !bounds.isEmpty, bounds.min.x.isFinite, bounds.max.x.isFinite else {
            return OrbitCamera(target: .zero, yaw: OrbitCamera.overviewYaw,
                               pitch: OrbitCamera.overviewPitch, distance: 10)
        }
        return .framing(min: bounds.min, max: bounds.max, fovDegrees: fovDegrees, aspect: aspect)
    }

    private func closeControls() {
        if showingControls { showingControls = false }
    }

    func orbit(dx: CGFloat, dy: CGFloat) {
        closeControls()
        pose?.orbit(dx: Float(dx) * Self.orbitPerPoint, dy: Float(dy) * Self.orbitPerPoint)
    }

    func pan(dx: CGFloat, dy: CGFloat) {
        closeControls()
        pose?.pan(dx: Float(dx), dy: Float(dy), viewHeight: Float(viewSize.height), fovDegrees: Self.fovDegrees)
    }

    func zoom(by factor: CGFloat) {
        closeControls()
        pose?.zoom(by: Float(factor))
    }

    #if !os(visionOS)
    /// Keep the scene's free camera in step: present and posed while no
    /// shot is selected, gone while one is (the shot camera takes over).
    func sync<Content: RealityViewContentProtocol>(_ content: inout Content, lookingThroughShot: Bool) {
        placePendingStart()
        let existing = content.entities.first { $0.name == "free-camera" }
        guard !lookingThroughShot, let pose else {
            if let existing { content.remove(existing) }
            return
        }
        let camera: PerspectiveCamera
        if let existing = existing as? PerspectiveCamera {
            camera = existing
        } else {
            camera = PerspectiveCamera()
            camera.name = "free-camera"
            camera.camera.fieldOfViewInDegrees = Self.fovDegrees
            content.add(camera)
        }
        camera.look(at: pose.target, from: pose.eye, relativeTo: nil)
    }
    #endif
}

// MARK: - Gestures

/// A transparent layer over the world view that turns pointer, touch
/// and trackpad input into the free camera's orbit, zoom and pan.
struct CameraInput: View {
    let rig: CameraRig

    var body: some View {
        #if os(macOS)
        MacCameraInput(handlers: handlers)
        #elseif os(iOS)
        TouchCameraInput(handlers: handlers)
        #else
        EmptyView()
        #endif
    }

    private var handlers: CameraInputHandlers {
        let rig = rig
        return CameraInputHandlers(
            orbit: { rig.orbit(dx: $0, dy: $1) },
            pan: { rig.pan(dx: $0, dy: $1) },
            zoom: { rig.zoom(by: $0) }
        )
    }
}

struct CameraInputHandlers {
    /// Points of drag, x right and y down.
    var orbit: @MainActor (CGFloat, CGFloat) -> Void
    /// Points of drag, x right and y down.
    var pan: @MainActor (CGFloat, CGFloat) -> Void
    /// Above 1 moves closer.
    var zoom: @MainActor (CGFloat) -> Void
}

#if os(macOS)
/// macOS: drag orbits; Shift-drag, right-drag or middle-drag pans; a
/// trackpad's two-finger drag pans; a mouse's scroll wheel and a
/// trackpad's pinch zoom.
private struct MacCameraInput: NSViewRepresentable {
    let handlers: CameraInputHandlers

    func makeNSView(context: Context) -> InputView {
        let view = InputView()
        view.handlers = handlers
        return view
    }

    func updateNSView(_ view: InputView, context: Context) {
        view.handlers = handlers
    }

    final class InputView: NSView {
        var handlers: CameraInputHandlers?

        override func mouseDragged(with event: NSEvent) {
            if event.modifierFlags.contains(.shift) {
                handlers?.pan(event.deltaX, event.deltaY)
            } else {
                handlers?.orbit(event.deltaX, event.deltaY)
            }
        }

        override func rightMouseDragged(with event: NSEvent) {
            handlers?.pan(event.deltaX, event.deltaY)
        }

        override func otherMouseDragged(with event: NSEvent) {
            handlers?.pan(event.deltaX, event.deltaY)
        }

        override func scrollWheel(with event: NSEvent) {
            if event.hasPreciseScrollingDeltas {
                // A trackpad's two-finger drag: the world follows the
                // fingers whichever way the system scrolls.
                let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
                handlers?.pan(event.scrollingDeltaX * sign, event.scrollingDeltaY * sign)
            } else {
                // A wheel: away from you moves closer.
                handlers?.zoom(exp(event.scrollingDeltaY * 0.1))
            }
        }

        override func magnify(with event: NSEvent) {
            handlers?.zoom(1 + event.magnification)
        }
    }
}
#endif

#if os(iOS)
/// iPhone and iPad: one-finger drag orbits, two-finger drag pans, pinch
/// zooms. With a pointer on iPad: drag orbits, Shift-drag pans, a trackpad's two-finger drag pans, its pinch and a
/// mouse's scroll wheel zoom.
private struct TouchCameraInput: UIViewRepresentable {
    let handlers: CameraInputHandlers

    func makeUIView(context: Context) -> InputView {
        let view = InputView()
        view.handlers = handlers
        return view
    }

    func updateUIView(_ view: InputView, context: Context) {
        view.handlers = handlers
    }

    final class InputView: UIView, UIGestureRecognizerDelegate {
        var handlers: CameraInputHandlers?

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear

            let one = UIPanGestureRecognizer(target: self, action: #selector(oneFinger(_:)))
            one.minimumNumberOfTouches = 1
            one.maximumNumberOfTouches = 1
            let two = UIPanGestureRecognizer(target: self, action: #selector(twoFingers(_:)))
            two.minimumNumberOfTouches = 2
            two.maximumNumberOfTouches = 2
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
            // Scrolling with no touches: a trackpad's two-finger drag
            // (continuous) pans, a mouse wheel (discrete) zooms.
            let trackpad = UIPanGestureRecognizer(target: self, action: #selector(twoFingers(_:)))
            trackpad.allowedScrollTypesMask = .continuous
            trackpad.maximumNumberOfTouches = 0
            let wheel = UIPanGestureRecognizer(target: self, action: #selector(wheel(_:)))
            wheel.allowedScrollTypesMask = .discrete
            wheel.maximumNumberOfTouches = 0
            for recognizer in [one, two, pinch, trackpad, wheel] as [UIGestureRecognizer] {
                recognizer.delegate = self
                addGestureRecognizer(recognizer)
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }

        private func take(_ pan: UIPanGestureRecognizer) -> CGPoint {
            let t = pan.translation(in: self)
            pan.setTranslation(.zero, in: self)
            return t
        }

        @objc private func oneFinger(_ pan: UIPanGestureRecognizer) {
            let t = take(pan)
            // A pointer's Shift-drag, or a secondary-button drag when
            // UIKit delivers one, pans.
            if pan.modifierFlags.contains(.shift) || pan.buttonMask.contains(.secondary) {
                handlers?.pan(t.x, t.y)
            } else {
                handlers?.orbit(t.x, t.y)
            }
        }

        @objc private func twoFingers(_ pan: UIPanGestureRecognizer) {
            let t = take(pan)
            handlers?.pan(t.x, t.y)
        }

        @objc private func pinch(_ pinch: UIPinchGestureRecognizer) {
            handlers?.zoom(pinch.scale)
            pinch.scale = 1
        }

        @objc private func wheel(_ pan: UIPanGestureRecognizer) {
            let t = take(pan)
            handlers?.zoom(exp(t.y * 0.01))
        }
    }
}
#endif
