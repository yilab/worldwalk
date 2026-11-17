// Behaviors, drawn: the world's motion, posed every frame.
//
// The package does the posing — `WorldMotion` evaluates every behavior as
// a function of folded time from the authored transform, in array order,
// about its pivot (spec/world.md "Behavior and triggers"). This file
// carries those numbers onto the RealityKit nodes SceneBuilder made, the
// way SceneBuilder carries the shapes, and keeps the clock: folded time
// runs from load, pauses and seeks — and since every behavior is a
// function of that time, a seek lands exactly where the clock says.

import SwiftUI
import RealityKit
import OpenWorldFormat

/// Folded time, in seconds from load: what the behaviors are functions of.
@MainActor
@Observable
final class WorldClock {
    var time: Double = 0
    var isPlaying = true

    /// When the clock last ticked, on the system's monotonic clock.
    @ObservationIgnored private var lastTick: TimeInterval?

    /// Advance by the real time since the last tick, while playing. Two
    /// scenes ticking one clock in the same frame advance it once; a stall
    /// (a hidden window, a breakpoint) resumes where it left off instead of
    /// leaping the world ahead.
    func tick(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        defer { lastTick = now }
        guard isPlaying, let lastTick else { return }
        time += min(max(now - lastTick, 0), 0.25)
    }

    /// Back to load, playing.
    func restart() {
        time = 0
        isPlaying = true
    }
}

/// One world's motion and clock, shared by every node it poses.
@MainActor
final class MotionDriver {
    let motion: WorldMotion
    let clock: WorldClock

    init(motion: WorldMotion, clock: WorldClock) {
        self.motion = motion
        self.clock = clock
    }

    /// Pose every animated node at the clock's time.
    func pose(_ nodes: [Int: Entity]) {
        for (id, pose) in motion.poses(at: clock.time) {
            nodes[id]?.transform = Transform(pose)
        }
    }
}

/// Marks a node a behavior moves: which world entity it is, and the
/// driver that poses it.
struct BehaviorComponent: Component {
    let id: Int
    let driver: MotionDriver
}

/// Every frame: tick each world's clock once, pose that world once, and
/// set each animated node's transform from its pose.
struct BehaviorSystem: System {
    static let query = EntityQuery(where: .has(BehaviorComponent.self))

    init(scene: RealityKit.Scene) {}

    mutating func update(context: SceneUpdateContext) {
        var posed: [ObjectIdentifier: [Int: Pose]] = [:]
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard let marker = entity.components[BehaviorComponent.self] else { continue }
            let key = ObjectIdentifier(marker.driver)
            if posed[key] == nil {
                marker.driver.clock.tick()
                posed[key] = marker.driver.motion.poses(at: marker.driver.clock.time)
            }
            if let pose = posed[key]?[marker.id] {
                entity.transform = Transform(pose)
            }
        }
    }
}

extension BuiltScene {
    /// Hand the animated nodes to the behavior system, posed at the clock's
    /// time already, so the first frame doesn't flash the authored one.
    @MainActor
    func animate(_ motion: WorldMotion, clock: WorldClock) {
        guard !motion.animated.isEmpty else { return }
        let driver = MotionDriver(motion: motion, clock: clock)
        for id in motion.animated {
            nodes[id]?.components.set(BehaviorComponent(id: id, driver: driver))
        }
        driver.pose(nodes)
    }
}

/// The clock's controls, over the viewport: play and pause (space), back
/// to load, and a scrubber — drag it and the world is posed at that time,
/// since every behavior is a function of it.
struct Transport: View {
    @Bindable var clock: WorldClock
    @State private var wasPlaying = false

    var body: some View {
        HStack(spacing: 12) {
            Button {
                clock.isPlaying.toggle()
            } label: {
                Image(systemName: clock.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 16)
            }
            .keyboardShortcut(.space, modifiers: [])
            .help(clock.isPlaying ? "Pause" : "Play")
            Button {
                clock.restart()
            } label: {
                Image(systemName: "backward.end.fill")
            }
            .help("Back to load")
            Slider(value: $clock.time, in: 0...span) { editing in
                // Hold the clock while the scrubber is held.
                if editing {
                    wasPlaying = clock.isPlaying
                    clock.isPlaying = false
                } else {
                    clock.isPlaying = wasPlaying
                }
            }
            .frame(minWidth: 120)
            Text(Self.format(clock.time))
                .font(.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 64, alignment: .trailing)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .frame(maxWidth: 520)
        .padding(.bottom, 16)
        .padding(.horizontal, 16)
    }

    /// The scrubber's span: a minute, growing by the minute as the clock
    /// runs past it.
    private var span: Double {
        max(60, ((clock.time + 1) / 60).rounded(.up) * 60)
    }

    /// "12.34 s", "1:02.5".
    static func format(_ seconds: Double) -> String {
        if seconds < 60 { return String(format: "%.2f s", seconds) }
        let minutes = Int(seconds / 60)
        return String(format: "%d:%04.1f", minutes, seconds - Double(minutes) * 60)
    }
}
