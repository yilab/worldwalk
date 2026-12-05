// Worldwalk — walk a .world.
//
// The Open World Format's Apple viewer: open a package folder, fold
// it, step in. The fold (through the OpenWorldFormat package) is the
// engine; RealityKit draws what it says, and the behaviors move it on
// folded time; the sidebar shows the receipts — branches, edits, state,
// what moves. SwiftUI throughout, one codebase for macOS, iOS, iPadOS
// and visionOS.

import SwiftUI
import RealityKit
import UniformTypeIdentifiers
import OpenWorldFormat

@main
struct WorldwalkApp: App {
    @State private var document = WorldDocument()

    init() {
        #if os(macOS)
        // `worldwalk <folder>`: without this AppKit takes the path for a
        // file to open at launch, finds no way to open it, and skips the
        // first window — the app ran with no window at all. The path is
        // the launch argument ContentView reads instead.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        #endif
        BehaviorComponent.registerComponent()
        BehaviorSystem.registerSystem()
    }

    var body: some SwiftUI.Scene {
        WindowGroup {
            ContentView()
                .environment(document)
                #if os(macOS)
                // A floor for the Mac window only: on iPhone a 900-point
                // minimum pushed the content off the screen.
                .frame(minWidth: 900, minHeight: 600)
                #endif
        }
        #if os(macOS)
        .windowStyle(.automatic)
        .defaultSize(width: 1100, height: 700)
        #endif
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open World…") { NotificationCenter.postOpenWorld() }
                    .keyboardShortcut("o")
            }
            #if os(macOS)
            CommandGroup(replacing: .help) {
                Button("Controls") {
                    NotificationCenter.default.post(name: .worldwalkControls, object: nil)
                }
            }
            #endif
        }
    }
}

/// File > Open routed through a notification — the button lives in
/// several places (welcome view, toolbar), and they all funnel here.
extension Notification.Name {
    static let worldwalkOpen = Notification.Name("worldwalk.open")
}

extension NotificationCenter {
    static func postOpenWorld() {
        NotificationCenter.default.post(name: .worldwalkOpen, object: nil)
    }
}

struct ContentView: View {
    @Environment(WorldDocument.self) private var document
    @State private var isPresentingOpen = false
    @State private var loadedLaunchArgument = false
    /// On iPhone (compact width) the split view shows one column: open
    /// on the world, with the receipts one step back.
    @State private var compactColumn = NavigationSplitViewColumn.detail
    /// The free camera: the viewer's own, kept across branch switches,
    /// reset when a world loads.
    @State private var rig = CameraRig()

    var body: some View {
        @Bindable var document = document
        Group {
            if let folded = document.folded, let world = document.world {
                main(folded: folded, world: world)
            } else {
                welcome
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(rig)
        .fileImporter(
            isPresented: $isPresentingOpen,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                rig.reset()
                document.load(url: url)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .worldwalkOpen)) { _ in
            isPresentingOpen = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .worldwalkControls)) { _ in
            // The card names the free camera's controls: open it there.
            guard document.folded != nil else { return }
            document.selectedShot = nil
            rig.showingControls = true
        }
        .onAppear {
            guard !loadedLaunchArgument else { return }
            loadedLaunchArgument = true
            if let path = Self.launchPath(CommandLine.arguments) {
                rig.reset()
                document.load(url: URL(fileURLWithPath: path))
            }
        }
    }

    /// The world folder named on the command line: the first argument
    /// that is neither a flag nor a flag's value (`-AppleLanguages (en)`,
    /// Xcode's `-NSDocumentRevisionsDebugMode YES`).
    nonisolated static func launchPath(_ arguments: [String]) -> String? {
        var rest = arguments.dropFirst()
        while let argument = rest.popFirst() {
            guard argument.hasPrefix("-") else { return argument }
            if !argument.hasPrefix("-psn_") { _ = rest.popFirst() }
        }
        return nil
    }

    // MARK: - The world view

    private func main(folded: FoldState, world: WorldPackage) -> some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            Sidebar(folded: folded, world: world)
        } detail: {
            Worldport()
                .navigationTitle(document.worldName)
                .toolbar {
                    if document.tips.count > 1 {
                        ToolbarItem(placement: .primaryAction) {
                            Picker("Branch", selection: Binding(
                                get: { document.selectedTip ?? document.folded?.path?.last ?? "" },
                                set: { document.selectedTip = $0; document.refold() }
                            )) {
                                ForEach(document.tips, id: \.self) { tip in
                                    Text("tip \(tip)").tag(tip)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                    }
                    if !document.shots.isEmpty {
                        // Look through a shot (ext-cinematography): the
                        // fold's shot list, as the package orders it.
                        ToolbarItem(placement: .primaryAction) {
                            Picker("Shot", selection: Binding(
                                get: { document.selectedShot ?? "" },
                                set: { document.selectedShot = $0.isEmpty ? nil : $0 }
                            )) {
                                Text("Free camera").tag("")
                                ForEach(document.shots, id: \.id) { shot in
                                    Text(shot.name).tag(shot.name)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                    }
                    #if !os(visionOS)
                    // The whole world in view, from a fixed angle above;
                    // pressed again, back to the view from before.
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            document.selectedShot = nil
                            rig.toggleOverview()
                        } label: {
                            Label(rig.isOverview ? "Back" : "Overview",
                                  systemImage: rig.isOverview ? "arrow.uturn.backward" : "scope")
                        }
                        .help(rig.isOverview ? "Back to the view before the overview" : "Frame the whole world")
                    }
                    #endif
                    #if os(iOS)
                    // The controls card again, from the toolbar's overflow.
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Controls", systemImage: "questionmark.circle") {
                            NotificationCenter.default.post(name: .worldwalkControls, object: nil)
                        }
                    }
                    #endif
                    ToolbarItem(placement: .primaryAction) {
                        Button("Open…") { isPresentingOpen = true }
                    }
                }
        }
        .navigationSplitViewColumnWidth(min: 240, ideal: 280)
    }

    // MARK: - The welcome view

    private var welcome: some View {
        VStack(spacing: 24) {
            Image(systemName: "globe.americas")
                .font(.system(size: 64))
                .foregroundStyle(.tertiary)
            Text("Worldwalk")
                .font(.largeTitle.bold())
            Text("Walk a `.world`.")
                .font(.title3)
                .foregroundStyle(.secondary)
            Button("Open a World…") { isPresentingOpen = true }
                .buttonStyle(.borderedProminent)
            if let error = document.errorText {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }
            Text("""
                A `.world` is a folder: `manifest.json`, an optional \
                `ops.jsonl` session log, an optional `state.json`. The \
                conformance worlds and examples live in the format's \
                repository — open one and step in.
                """)
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: 420)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

// MARK: - The viewport

/// RealityKit draws the fold; the background color is the one the
/// manifest's environment declares. A selected shot (ext-cinematography)
/// puts a camera at that setup's view, letterboxed to its frame.
struct Worldport: View {
    @Environment(WorldDocument.self) private var document
    @Environment(CameraRig.self) private var rig
    /// The controls card has been shown on this device: the viewer's own
    /// preference, never written into a package.
    @AppStorage("controlsCardShown") private var controlsCardShown = false

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let frame = document.selectedCamera.map { frameOf($0.camera) }
            let lookingThroughShot = document.selectedCamera != nil
            // Read here so a moved free camera runs `update` again.
            let pose = rig.pose
            ZStack {
                if let rgb = document.folded?.environment?.backgroundColor,
                   rgb.count >= 3 {
                    Color(red: rgb[0], green: rgb[1], blue: rgb[2])
                        .ignoresSafeArea()
                }
                RealityView { content in
                    #if !os(visionOS)
                    // The virtual (non-AR) camera. On iOS and iPadOS a
                    // RealityView's camera content shows an AR camera view
                    // unless the app asks otherwise; a world viewer draws
                    // the world, not the room, and needs no camera access.
                    // macOS is always non-AR; asking is harmless there.
                    content.camera = .virtual
                    #endif
                    if let folded = document.folded,
                       let world = document.world,
                       let scene = try? SceneBuilder.makeRoot(from: folded, manifest: world.manifest) {
                        // The behaviors pose the scene from here on, at the
                        // document's clock (BehaviorSystem).
                        scene.animate(document.motion, clock: document.clock)
                        content.add(scene.root)
                        #if !os(visionOS)
                        rig.root = scene.root
                        // Where the free camera starts, once per world:
                        // the manifest camera, else the drawn world framed.
                        rig.placeStart(camera: folded.camera)
                        #endif
                    }
                    Self.syncCameras(&content, document: document, rig: rig, size: size)
                } update: { content in
                    _ = pose
                    Self.syncCameras(&content, document: document, rig: rig, size: size)
                }
                .ignoresSafeArea()
                #if !os(visionOS)
                // The size RealityKit draws at: the view's frame plus the safe
                // areas it ignores (under the toolbar, the home indicator).
                .onGeometryChange(for: CGSize.self, of: { proxy in
                    let inset = proxy.safeAreaInsets
                    return CGSize(width: proxy.size.width + inset.leading + inset.trailing,
                                  height: proxy.size.height + inset.top + inset.bottom)
                }) { rig.setViewSize($0) }
                #endif
                #if !os(visionOS)
                // The free camera's gestures; off while looking through a
                // shot, back where they were left with "Free camera".
                if !lookingThroughShot {
                    CameraInput(rig: rig)
                        .ignoresSafeArea()
                }
                if rig.showingControls && !lookingThroughShot {
                    ControlsCard { rig.showingControls = false }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                #endif
                if let frame {
                    Letterbox(aspect: frame.aspect, size: size)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                // The clock, when something moves.
                if !document.motion.animated.isEmpty {
                    Transport(clock: document.clock)
                }
            }
        }
        #if !os(visionOS)
        // The first world this device opens in the free camera shows the
        // controls card, once; Controls brings it back.
        .onChange(of: rig.pose != nil, initial: true) { _, placed in
            guard placed, !controlsCardShown, document.selectedCamera == nil else { return }
            controlsCardShown = true
            rig.showingControls = true
        }
        #endif
        .id(document.foldGeneration)  // a new fold is a new scene
    }

    /// Both cameras follow the selection: the shot camera, then the free one.
    @MainActor
    private static func syncCameras<Content: RealityViewContentProtocol>(
        _ content: inout Content, document: WorldDocument, rig: CameraRig, size: CGSize
    ) {
        syncShotCamera(&content, document: document, size: size)
        #if !os(visionOS)
        rig.sync(&content, lookingThroughShot: document.selectedCamera != nil)
        #endif
    }

    /// The scene's shot camera follows the selection: placed (or
    /// replaced) when a shot is selected, removed for the free camera.
    /// Its vertical field of view is widened when the window is taller
    /// than the frame, so the letterboxed band still shows exactly the
    /// frame's field of view.
    @MainActor
    private static func syncShotCamera<Content: RealityViewContentProtocol>(
        _ content: inout Content, document: WorldDocument, size: CGSize
    ) {
        #if !os(visionOS)
        if let existing = content.entities.first(where: { $0.name == "shot-camera" }) {
            content.remove(existing)
        }
        guard let folded = document.folded, let selected = document.selectedCamera else { return }
        let built = SceneBuilder.shotCamera(selected.entity, selected.camera, in: folded)
        built.camera.camera.fieldOfViewInDegrees = Float(Letterbox.viewFov(frame: built.frame, size: size))
        content.add(built.camera)
        #endif
    }
}

/// The bars that letterbox a shot's frame into the window: side bars
/// when the window is wider than the frame, top and bottom bars when it
/// is taller — the largest centred rectangle of the frame's aspect, the
/// way the format's web renderer letterboxes its canvas.
struct Letterbox: View {
    let aspect: Double
    let size: CGSize

    var body: some View {
        let (w, h) = (size.width, size.height)
        let frameWidth = min(w, h * aspect)
        let frameHeight = min(h, w / aspect)
        let sideBar = max(0, (w - frameWidth) / 2)
        let topBar = max(0, (h - frameHeight) / 2)
        ZStack {
            HStack(spacing: 0) {
                Color.black.frame(width: sideBar)
                Spacer(minLength: 0)
                Color.black.frame(width: sideBar)
            }
            VStack(spacing: 0) {
                Color.black.frame(height: topBar)
                Spacer(minLength: 0)
                Color.black.frame(height: topBar)
            }
        }
    }

    /// The vertical field of view the window's camera needs so that the
    /// letterboxed frame shows the shot's `vfov`: the frame's own when
    /// the window is wider than the frame (the frame fills the height),
    /// wider by the ratio of window to frame height otherwise.
    static func viewFov(frame: CameraFrame, size: CGSize) -> Double {
        let (w, h) = (Double(size.width), Double(size.height))
        guard w > 0, h > 0, w / h < frame.aspect else { return frame.vfovDegrees }
        let frameHeight = w / frame.aspect
        let half = tan(frame.vfovDegrees / 2 * .pi / 180) * h / frameHeight
        return 2 * atan(half) * 180 / .pi
    }
}

// MARK: - The sidebar: the receipts

/// The fold, itemized — the world, its branches, its state, its
/// entities. A viewer that shows its work.
struct Sidebar: View {
    let folded: FoldState
    let world: WorldPackage

    var body: some View {
        List {
            Section("World") {
                row("name", folded.name)
                row("entities", "\(folded.entities.count)")
                row("edits applied", "\(folded.appliedEdits)")
                row("log entries", "\(world.entries.count)")
                if !document.motion.animated.isEmpty {
                    row("moving", "\(document.motion.animated.count)")
                }
            }
            if documentTips.count > 1 {
                Section("Branches") {
                    ForEach(documentTips, id: \.self) { tip in
                        Label(tip, systemImage:
                                tip == (folded.path?.last ?? "") ? "arrow.right.circle.fill" : "arrow.turn.branch")
                    }
                }
            }
            if !document.shots.isEmpty {
                // The shot list (ext-cinematography): name, lens, size —
                // the numbers a board carries; select one to look through it.
                Section("Shots") {
                    ForEach(document.shots, id: \.id) { shot in
                        Button {
                            document.selectedShot = document.selectedShot == shot.name ? nil : shot.name
                        } label: {
                            Label {
                                HStack {
                                    Text(shot.name).font(.body.monospaced())
                                    Spacer()
                                    Text(Self.lens(shot, in: folded))
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: document.selectedShot == shot.name ? "camera.fill" : "camera")
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !folded.audioEmitters.isEmpty {
                Section("Audio emitters") {
                    ForEach(folded.audioEmitters.keys.sorted(), id: \.self) { name in
                        Label(name, systemImage: "speaker.wave.2")
                    }
                }
            }
            if !documentValues.isEmpty {
                Section("State") {
                    ForEach(documentValues.keys.sorted(), id: \.self) { key in
                        HStack {
                            Text(key).font(.body.monospaced())
                            Spacer()
                            Text(Self.render(documentValues[key] ?? .null))
                                .font(.body.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Entities") {
                ForEach(folded.entities, id: \.id) { entity in
                    Label {
                        HStack {
                            Text(entity.name)
                            Spacer()
                            // Its behaviors, in the order they apply; a kind
                            // this reader carries without running reads
                            // "unknown".
                            Text(entity.behaviors.map(\.kind).joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: Self.icon(entity))
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    @Environment(WorldDocument.self) private var document
    private var documentTips: [String] { document.tips }
    private var documentValues: [String: JSONValue] { document.stateValues }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }

    /// A shot's lens and size, as the package reads them: "50 mm · MCU".
    private static func lens(_ shot: ShotEntry, in folded: FoldState) -> String {
        let camera = folded.entities.first { $0.id == shot.id }
            .flatMap(OpenWorldFormat.CameraComponent.of)
        var parts: [String] = []
        if let camera { parts.append("\(Self.render(.number(camera.focalLengthMm))) mm") }
        if let size = shot.shot["size"]?.string { parts.append(size) }
        return parts.joined(separator: " · ")
    }

    private static func icon(_ entity: WorldEntity) -> String {
        if entity.light != nil { return "sun.max" }
        if OpenWorldFormat.CameraComponent.of(entity) != nil { return "camera" }
        if entity.fields["instance_of"] != nil { return "square.on.square" }
        if entity.parent != nil { return "arrow.down.right" }
        return "cube"
    }

    /// State values as compact literals.
    nonisolated static func render(_ value: JSONValue) -> String {
        switch value {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let n):
            return n == n.rounded() && abs(n) < 1e15
                ? String(Int(n)) : String(format: "%.3g", n)
        case .string(let s): return "\"\(s)\""
        case .array(let a): return "[\(a.map(render).joined(separator: ", "))]"
        case .object(let o):
            return "{\(o.sorted { $0.key < $1.key }.map { "\($0.key): \(render($0.value))" }.joined(separator: ", ")))}"
        }
    }
}
