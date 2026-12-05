# worldwalk

**Walk a `.world`.** The Open World Format's viewer for Apple
platforms: open a package folder, fold it, step in. One SwiftUI +
RealityKit codebase for macOS, iOS, iPadOS and visionOS.

The fold is the engine — [the format's Swift package][owf-swift]
parses the manifest, folds the session log, resolves the branch, poses
every behavior at folded time, and this app draws exactly what the
package says, adding no format semantics of its own. The sidebar shows
the receipts: entity count, edits applied, the branch tips, the state
values at the folded tip, what moves and how.

[owf-swift]: https://github.com/openworldformat/openworldformat/tree/main/swift

## Run

The Apple app lives in [`apple/`](apple/) (SwiftUI + RealityKit, one
codebase for macOS, iOS, iPadOS and visionOS); the Android app lives
in [`android/`](android/) (Compose, riding the format's Kotlin package
through a Gradle composite build). One product, one repo, two platform
trees.

```bash
# Android (needs the Android SDK; bundles the hello-world demo world)
cd android
./gradlew :app:assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

The Android app opens straight into the bundled demo world (a copy of
the spec repo's `examples/hello-world`); Open… picks any `.world`
folder through the system folder picker. Its v0 renderer is a
dependency-free painter's-algorithm canvas — perspective projection,
lambert shading from the fold's own directional light, orbit by drag
and zoom by pinch about a target point, an Overview button that frames
the world (and goes back) —
with Filament/SceneView as the upgrade path. Both platforms show the
same receipts the fold produces: entity count, edits applied, branch
tips, state values.

```bash
# Apple: from this checkout, next to the openworldformat clone
cd apple
swift run worldwalk ../../openworldformat/examples/hello-world
swift run worldwalk /path/to/any/.world/folder
```

Or open `apple/worldwalk.xcodeproj` (scheme `worldwalk`) and run on a
Mac, an iPhone or iPad, or a Vision Pro. Without an argument it opens
empty: use *File → Open World…* (⌘O) and pick a `.world` folder. A
conformance world is a bare `manifest.json` — put one in a folder of
its own as `manifest.json` and open the folder.

The format comes in as the spec repository's Swift package, by its
bare semver tags (`from: "0.5.0"`, both in `Package.swift` and in the
Xcode project). To work against the sibling checkout, swap in
`.package(path: "../../openworldformat")` locally.

## What it draws

- **All twelve parametric shapes** — cuboid, sphere, cylinder, cone,
  capsule, torus, plane, pyramid, tetrahedron, icosahedron, wedge,
  prism, each as the spec's geometry table states it. RealityKit
  generates five of them; the rest are built by hand (lathe meshes and
  flat-shaded polyhedra, wound outward).
- **Materials** — PBR colour (sRGB), roughness, metallic, reflectance,
  emissive (linear: above 1 it glows); the alpha as the spec reads it —
  a colour below 1 with no `alpha_mode` draws blended, `opaque` ignores
  the alpha, `mask` cuts at its cutoff (`add` and `multiply` draw
  blended, the nearest RealityKit has); `unlit`; `double_sided`. The
  schema's defaults where a material is silent.
- **Lights** — directional (lux), point (lumens) and spot, the spot's
  cone from its inner and outer angles; directional and spot lights
  aimed along their `direction` and casting shadows unless told not
  to; a light and a shape on one entity both drawn; the environment's
  ambient approximated by two soft fills.
- **Hierarchy and transforms** — parenting (an entity with nothing to
  draw still holds its children where its transform puts them),
  position, rotation (intrinsic XYZ degrees, the package's `Pose`),
  scale, visibility.
- **Behaviors** — all eight run from load (orbit, spin, bob, look_at,
  pulse, path_follow, bounce, swing), posed every frame by the
  package's `WorldMotion` as functions of folded time from the
  authored transform, in array order, spin, pulse and swing about
  their pivot — the wheel on its axle, the sign on its hook, the block
  breathing on the ground. A clock over the viewport plays, pauses
  (space) and seeks; a seek lands where the clock says. A kind this
  reader doesn't know is carried and never run, and the sidebar lists
  each entity's behaviors.
- **Instances** — `instance_of` resolves against the manifest's
  `creations`, parts parented, per-part `overrides` patched with the
  fold's own patch semantics (absent = unchanged, null = clear,
  value = set).
- **Branches** — a log with tips gets a branch picker; picking one
  re-folds to that tip. The viewer is the history.
- **State** — the typed state document folds per branch and shows in
  the sidebar, the way a save game would.
- **Shots** — a world with `ext-cinematography` cameras gets a shot
  list in the sidebar (name, lens, size) and a shot picker; looking
  through one places the camera where the package's reference derives
  it — through parents, `aim_entity` resolved in the fold — with the
  frame's field of view, letterboxed to its aspect. The free camera is
  one click back.
- **A free camera** (macOS, iOS, iPadOS) — a perspective camera the
  viewer owns, orbiting a target point. It starts at the manifest
  camera's `position`, looking at its `look_at`, when the world gives
  both; otherwise it frames everything drawn. On a Mac: drag to orbit;
  Shift-drag, right-drag or a trackpad's two-finger drag to pan; the
  scroll wheel or a pinch to zoom. On iPhone and iPad: one finger
  orbits, two fingers pan, pinch zooms; with a pointer on iPad, drag
  orbits, Shift-drag or a trackpad's two-finger drag pans, and the
  scroll wheel or a pinch zooms. Looking through a shot turns the
  gestures off; *Free camera* brings them back where they were left.
  The pose is the viewer's own and is never written anywhere. The
  world view asks for RealityKit's virtual camera, so iPhone and iPad
  draw the world, never the room. The first time a world opens in the
  free camera, a small card names these controls and the Overview
  button; it closes with *Got it* or on the first gesture, never
  returns by itself, and comes back from *Controls* (the toolbar's
  overflow on iPhone and iPad, the Help menu on a Mac). Whether it has
  been shown is remembered on the device only. visionOS keeps its own
  system camera and shows no card.
- **Overview** (Apple and Android) — one button frames the whole
  world: everything drawn fits the view, from a fixed three-quarter
  angle above. Pressed again (*Back*), it returns to the view from
  before. The bounds are the renderer's own geometry — RealityKit's
  visual bounds of the scene, or what the Android canvas projects —
  not a format rule. On Android the controls card (drag, pinch,
  Overview) shows once the same way, and a *Controls* button beside
  Overview brings it back.

## What it doesn't (yet) — the must-ignore side

The manifest camera beyond its starting pose (its `fov_degrees` and
anything else it carries), the avatar, walking, textures
(`base_color_texture` needs the package's asset store), fog
(RealityKit has none), mesh assets (glTF), audio and the soundtrack's
modulations, tours, triggers, `ext-*` components (physics is a static
view here). The Android viewer draws the world at rest — behaviors
there are a to-do — and its camera starts from a fixed pose (not the
manifest camera) and does not pan. Each of those is a to-do, not a
refusal: *package → fold → RealityKit*, and now *→ folded time*.

## Repository

Part of the [Open World Format](https://openworldformat.org) family:
`openworldformat` (the spec), `worldprobe` (the inspector),
`worldwalk` (this viewer). Licensed under the
[Apache License 2.0](LICENSE).
