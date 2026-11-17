// One loaded .world package, folded — the document behind the app.
//
// The fold is the app's engine: load, fold at a tip, expose the
// summary and the scene. No format semantics live here.

import Foundation
import Observation
import OpenWorldFormat

@MainActor
@Observable
final class WorldDocument {
    var world: WorldPackage?
    var folded: FoldState?
    var selectedTip: String?
    var tips: [String] = []
    var stateValues: [String: JSONValue] = [:]
    var undeclaredKeys: [String] = []
    var errorText: String?

    /// The shot the viewport looks through (an `ext-cinematography`
    /// camera entity's name), or nil for the free camera.
    var selectedShot: String?

    /// Bumped on every successful fold — the view rebuilds the scene
    /// when it changes.
    var foldGeneration = 0

    /// The fold's motion: every entity's behaviors, decoded once by the
    /// package and posed each frame at the clock's time.
    var motion = WorldMotion([])

    /// Folded time. Kept across a branch switch, so two tips compare at
    /// the same moment; back to zero when a world loads.
    let clock = WorldClock()

    var worldName: String { world?.manifest.name ?? folded?.name ?? "" }

    /// The fold's shot list (`ext-cinematography`): the cameras carrying
    /// a shot, in order — read through the package, never derived here.
    var shots: [ShotEntry] {
        folded.map { shotList($0.entities) } ?? []
    }

    /// The selected shot's camera entity and component, when both exist
    /// in the fold on screen.
    var selectedCamera: (entity: WorldEntity, camera: OpenWorldFormat.CameraComponent)? {
        guard let folded, let shot = selectedShot,
              let entity = folded.entities.first(where: { $0.name == shot }),
              let camera = OpenWorldFormat.CameraComponent.of(entity) else { return nil }
        return (entity, camera)
    }

    /// Load a package folder and fold it at its default tip: `main`.
    func load(url: URL) {
        do {
            let started = url.startAccessingSecurityScopedResource()
            defer { if started { url.stopAccessingSecurityScopedResource() } }
            let package = try WorldPackage(directory: url)
            world = package
            folded = nil
            tips = try package.history().tips
            selectedTip = nil  // the default tip: main
            selectedShot = nil
            errorText = nil
            clock.restart()
            refold()
        } catch {
            errorText = "\(error.localizedDescription)"
        }
    }

    /// Fold at the selected tip — nil is the package's own: `refs.main`,
    /// else the last entry. The log folds from the base
    /// (`snapshots/base.json`, or the head when the log holds no edits),
    /// never from `manifest.json`, which in a head-first package is that
    /// fold already written down (spec/package.md).
    func refold() {
        guard let world else { return }
        do {
            let state = try selectedTip.map { try foldPath(world.base, world.entries, tip: $0) }
                ?? world.folded()
            folded = state
            motion = WorldMotion(state.entities)
            let chain = state.path?.compactMap { id in
                world.entries.first { $0.id == id }
            } ?? world.entries
            let result = foldState(world.stateDocument, chain)
            stateValues = result.values
            undeclaredKeys = result.undeclared
            // A shot that this tip doesn't hold falls back to the free camera.
            if let shot = selectedShot, !state.entities.contains(where: { $0.name == shot }) {
                selectedShot = nil
            }
            foldGeneration += 1
        } catch {
            errorText = "\(error.localizedDescription)"
        }
    }
}
