// The fold, made walkable: a FoldState becomes a RealityKit scene.
//
// Adds no format semantics of its own — shapes, materials, lights and
// transforms are read exactly as the document declares them, through the
// package's typed views (the Euler convention is `Pose`'s, the alpha rule
// `drawnAlphaMode`'s), and what this viewer doesn't carry yet (triggers,
// audio, tours, textures, `ext-*`) is must-ignored. Behaviors are posed
// every frame by `BehaviorSystem` (Motion.swift) onto the nodes built
// here. Units are meters in both worlds; Y is up in both.

import RealityKit
import OpenWorldFormat

#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformColor = UIColor
#endif

/// A built scene: the root the app adds to its RealityView, and every
/// world entity's node by id — what the behaviors pose each frame.
struct BuiltScene {
    let root: Entity
    let nodes: [Int: Entity]
}

@MainActor
enum SceneBuilder {

    static func makeRoot(from state: FoldState, manifest: WorldManifest) throws -> BuiltScene {
        let root = Entity()
        root.name = "world"

        // Instances resolve against the manifest's creations.
        let creations = Self.creations(manifest)

        // One RealityKit entity per folded world entity — an empty one for
        // an entity with nothing to draw (a group, a pivot, a camera), so
        // its children still stand where its transform puts them. A light
        // rides as a child, so a lamp can have a shape and a glow both.
        var nodes: [Int: Entity] = [:]
        var lights: [(node: Entity, def: LightDef)] = []
        for entity in state.entities {
            let node = Self.node(for: entity, creations: creations)
            if let def = entity.light {
                let light = Self.lightNode(def, name: "\(entity.name) light")
                node.addChild(light)
                lights.append((light, def))
            }
            nodes[entity.id] = node
        }
        for entity in state.entities {
            guard let node = nodes[entity.id] else { continue }
            if let parentId = entity.parent, let parent = nodes[parentId] {
                parent.addChild(node)
            } else {
                root.addChild(node)
            }
        }
        // With every parent in place, lights aim along their `direction`
        // in world space, as the reference renderer aims them.
        for light in lights {
            Self.aim(light.node, light.def)
        }

        // The environment's ambient light, if declared. RealityKit has
        // no ambient light — approximate with two soft fills (from
        // above and from the default camera), capped so neither
        // competes with a sun.
        if let env = state.environment,
           let ambient = env.ambientColor ?? env.backgroundColor {
            let tint = Self.srgb(ambient)
            let intensity = Float(min(env.ambientIntensity ?? 100, 450))
            root.addChild(Self.fillLight(
                name: "ambient-fill-overhead", tint: tint, intensity: intensity,
                toward: SIMD3(0, -1, 0)))
            root.addChild(Self.fillLight(
                name: "ambient-fill-camera", tint: tint, intensity: intensity * 0.4,
                toward: simd_normalize(SIMD3(0.3, -0.5, -1))))
        }

        return BuiltScene(root: root, nodes: nodes)
    }

    // MARK: - Shots (ext-cinematography)

    /// The RealityKit camera that looks through a shot: placed at the
    /// camera entity's view as the package derives it — through parents,
    /// `aim_entity` resolved in the fold — with the frame's vertical
    /// field of view. Letterboxing the frame's aspect into the window is
    /// the view's job (`Letterbox`); nothing here invents camera math.
    static func shotCamera(
        _ entity: WorldEntity, _ camera: OpenWorldFormat.CameraComponent, in state: FoldState
    ) -> (camera: PerspectiveCamera, frame: CameraFrame) {
        let view = viewOf(entity, camera, in: state.entities)
        let frame = frameOf(camera)
        let node = PerspectiveCamera()
        node.name = "shot-camera"
        node.camera.fieldOfViewInDegrees = Float(frame.vfovDegrees)
        let position = SIMD3<Float>(Float(view.position.x), Float(view.position.y), Float(view.position.z))
        let forward = SIMD3<Float>(Float(view.forward.x), Float(view.forward.y), Float(view.forward.z))
        let up = SIMD3<Float>(Float(view.up.x), Float(view.up.y), Float(view.up.z))
        node.look(at: position + forward, from: position, upVector: up, relativeTo: nil)
        return (node, frame)
    }

    /// A soft directional fill pointing `toward` the scene.
    private static func fillLight(
        name: String, tint: PlatformColor, intensity: Float, toward: SIMD3<Float>
    ) -> DirectionalLight {
        let light = DirectionalLight()
        light.name = name
        light.light.color = tint
        light.light.intensity = intensity
        light.orientation = simd_quatf(from: SIMD3(0, 0, -1), to: simd_normalize(toward))
        return light
    }

    // MARK: - One entity

    private static func node(for entity: WorldEntity, creations: [Int: JSONValue]) -> Entity {
        let node: Entity
        if let shape = entity.shape {
            node = ModelEntity(
                mesh: Self.mesh(shape, name: entity.name),
                materials: [Self.material(entity.material)])
        } else if let instanceOf = entity.fields["instance_of"],
                  let creationId = instanceOf["creation"]?.int,
                  let creation = creations[creationId] {
            node = Self.instanceNode(creation, instanceOf: instanceOf, name: entity.name)
        } else {
            node = Entity()
        }
        node.name = entity.name
        Self.place(node, entity.transform)
        return node
    }

    /// The authored transform, through the package's pose: position,
    /// rotation (intrinsic XYZ, as `Pose` states it), scale, visibility.
    private static func place(_ node: Entity, _ transform: WorldTransform?) {
        node.transform = Transform(Pose(transform))
        if transform?.visible == false { node.isEnabled = false }
    }

    // MARK: - Lights

    private static func lightNode(_ def: LightDef, name: String) -> Entity {
        let tint = Self.srgb(def.color)
        let shadows = def.shadows != false  // the schema's default: on
        switch def.lightType {
        case "point":
            let light = PointLight()
            light.name = name
            light.light.color = tint
            light.light.intensity = Float(def.intensity ?? 1000)  // lumens
            if let range = def.range { light.light.attenuationRadius = Float(range) }
            return light
        case "spot":
            let light = SpotLight()
            light.name = name
            light.light.color = tint
            light.light.intensity = Float(def.intensity ?? 1000)  // lumens
            if let range = def.range { light.light.attenuationRadius = Float(range) }
            // The cone, in radians from the light's direction (the
            // reference renderer's defaults when absent: 0.5 and 0).
            let cone = Self.spotCone(inner: def.innerAngle ?? 0, outer: def.outerAngle ?? 0.5)
            light.light.innerAngleInDegrees = cone.inner
            light.light.outerAngleInDegrees = cone.outer
            if shadows { light.shadow = SpotLightComponent.Shadow() }
            return light
        default:  // directional — the sun and the moon
            let light = DirectionalLight()
            light.name = name
            light.light.color = tint
            // Lux, capped a little under the conformance suns so pale
            // surfaces keep some range after RealityKit's exposure.
            light.light.intensity = Float(min(def.intensity ?? 1000, 9000))
            if shadows { light.shadow = DirectionalLightComponent.Shadow(maximumDistance: 40, depthBias: 2) }
            return light
        }
    }

    /// RealityKit's spot cone, in degrees: its angles are the cone's full
    /// apex, where the format measures off the light's axis — twice the
    /// format's angle. (Rendered to check: a spot 4 m over a floor with an
    /// outer angle of atan(0.5) lights a disc of 2 m radius only doubled.)
    static func spotCone(inner: Double, outer: Double) -> (inner: Float, outer: Float) {
        let degrees = { (radians: Double) in Float(radians * 2 * 180 / .pi) }
        return (degrees(min(inner, outer)), degrees(outer))
    }

    /// Directional and spot lights shine down their local −Z; turn that
    /// onto `direction`, a world-space vector — the reference renderer's
    /// defaults when absent: [0, −1, −0.5] for the sun, straight down for
    /// a spot. Point lights shine every way.
    private static func aim(_ light: Entity, _ def: LightDef) {
        let fallback: [Double]
        switch def.lightType {
        case "point": return
        case "spot": fallback = [0, -1, 0]
        default: fallback = [0, -1, -0.5]
        }
        let d = (def.direction?.count ?? 0) >= 3 ? def.direction! : fallback
        let direction = SIMD3<Float>(Float(d[0]), Float(d[1]), Float(d[2]))
        guard simd_length(direction) > 0 else { return }
        light.setOrientation(simd_quatf(from: SIMD3(0, 0, -1), to: simd_normalize(direction)), relativeTo: nil)
    }

    // MARK: - Instances (creations)

    /// `creations` from the manifest, indexed by id: prototypes whose
    /// `parts` are entity-shaped dictionaries.
    private static func creations(_ manifest: WorldManifest) -> [Int: JSONValue] {
        var byId: [Int: JSONValue] = [:]
        for creation in manifest.fields["creations"]?.array ?? [] {
            if let id = creation["id"]?.int {
                byId[id] = creation
            }
        }
        return byId
    }

    /// An instance renders its creation's parts (with per-part
    /// overrides), parented under one node at the instance's transform.
    private static func instanceNode(
        _ creation: JSONValue, instanceOf: JSONValue, name: String
    ) -> Entity {
        let root = Entity()
        root.name = name
        // part id → node, for parenting parts that name a part parent.
        var parts: [Int: Entity] = [:]
        for partJSON in creation["parts"]?.array ?? [] {
            guard let partId = partJSON["id"]?.int else { continue }
            let partName = partJSON["name"]?.string ?? "part-\(partId)"
            guard let shapeJSON = partJSON["shape"],
                  let shape = Shape(json: shapeJSON) else { continue }
            let mesh = Self.mesh(shape, name: partName)
            var model = ModelEntity(
                mesh: mesh,
                materials: [Self.material(partJSON["material"].map(MaterialDef.init(json:)))])
            model.name = partName
            var transform = WorldTransform(json: partJSON["transform"] ?? .null)
            // Overrides patch the part: same patch semantics as the fold.
            for overrideJSON in instanceOf["overrides"]?.array ?? [] {
                guard overrideJSON["part"]?.int == partId,
                      let patch = overrideJSON["patch"]?.object else { continue }
                Self.applyPatch(patch, toPart: partJSON, transform: &transform, model: &model, mesh: mesh)
            }
            Self.place(model, transform)
            parts[partId] = model
        }
        for partJSON in creation["parts"]?.array ?? [] {
            guard let partId = partJSON["id"]?.int, let node = parts[partId] else { continue }
            if let parentId = partJSON["parent"]?.int, let parent = parts[parentId] {
                parent.addChild(node)
            } else {
                root.addChild(node)
            }
        }
        return root
    }

    /// A part override: absent = unchanged, null = clear, value = set —
    /// the same rule entity patches follow. Only the fields the viewer
    /// carries (material, transform) are patched.
    private static func applyPatch(
        _ patch: [String: JSONValue], toPart partJSON: JSONValue,
        transform: inout WorldTransform, model: inout ModelEntity, mesh: MeshResource
    ) {
        if let materialJSON = patch["material"], materialJSON != .null {
            model.components.set(ModelComponent(
                mesh: mesh,
                materials: [Self.material(MaterialDef(json: materialJSON))]))
        }
        if let t = patch["transform"], t != .null {
            let merged = Self.mergeTransform(partJSON["transform"] ?? .null, t)
            transform = merged
        }
    }

    /// Field-wise transform merge: the override's present fields win.
    private static func mergeTransform(_ base: JSONValue, _ override: JSONValue) -> WorldTransform {
        var o = base.object ?? [:]
        for (key, value) in override.object ?? [:] {
            if value == .null { o.removeValue(forKey: key) } else { o[key] = value }
        }
        return WorldTransform(json: .object(o))
    }

    // MARK: - Meshes

    private static func mesh(_ shape: Shape, name: String) -> MeshResource {
        switch shape {
        case .cuboid(let x, let y, let z):
            return MeshResource.generateBox(size: SIMD3(Float(x), Float(y), Float(z)))
        case .sphere(let radius):
            return MeshResource.generateSphere(radius: Float(radius))
        case .cylinder(let radius, let height):
            return MeshResource.generateCylinder(height: Float(height), radius: Float(radius))
        case .cone(let radius, let height):
            return MeshResource.generateCone(height: Float(height), radius: Float(radius))
        case .capsule(let radius, let halfLength):
            return Self.capsule(radius: radius, halfLength: halfLength)
        case .torus(let majorRadius, let minorRadius):
            // The format's torus lies flat in XZ, the ring around +Y
            // (spec/world.md "The geometry of the shapes"), as this one does.
            return Self.torus(majorRadius: majorRadius, minorRadius: minorRadius)
        case .plane(let x, let z):
            return MeshResource.generatePlane(width: Float(x), depth: Float(z))
        case .pyramid(let baseX, let baseZ, let height):
            return flatMesh(name: name, triangles: Self.pyramid(baseX: baseX, baseZ: baseZ, height: height))
        case .tetrahedron(let radius):
            return flatMesh(name: name, triangles: Self.tetrahedron(radius: radius))
        case .icosahedron(let radius):
            return flatMesh(name: name, triangles: Self.icosahedron(radius: radius))
        case .wedge(let x, let y, let z):
            return flatMesh(name: name, triangles: Self.wedge(x: x, y: y, z: z))
        case .prism(let sides, let radius, let height):
            return flatMesh(name: name, triangles: Self.prism(sides: sides, radius: radius, height: height))
        }
    }

    // MARK: - Hand-built meshes

    /// A lathe/grid mesh: rings of points around Y, quads split into
    /// triangles, flat normals, winding auto-fixed against each face's
    /// local center (the closest point on the shape's axis works for
    /// capsules and tori alike).
    private static func lathedMesh(
        name: String, rings: Int, profile: [SIMD3<Float>], localCenter: (SIMD3<Float>) -> SIMD3<Float>
    ) -> MeshResource {
        var grid: [[SIMD3<Float>]] = []
        for i in 0..<rings {
            let angle = Float(i) / Float(rings) * 2 * .pi
            let c = cos(angle), s = sin(angle)
            // The profile is given in (radius, y); revolve it around Y.
            grid.append(profile.map { SIMD3($0.x * c, $0.y, $0.x * s) })
        }
        var triangles: [[SIMD3<Float>]] = []
        for i in 0..<rings {
            let j = (i + 1) % rings
            for k in 0..<(profile.count - 1) {
                let a = grid[i][k], b = grid[j][k]
                let c = grid[j][k + 1], d = grid[i][k + 1]
                triangles.append([a, b, c])
                triangles.append([a, c, d])
            }
        }
        return flatMesh(name: name, triangles: triangles, localCenter: localCenter)
    }

    /// A capsule: cylinder of ±halfLength, hemispherical caps.
    private static func capsule(radius: Double, halfLength: Double) -> MeshResource {
        let r = Float(radius), hl = Float(halfLength)
        var profile: [SIMD3<Float>] = []
        // Bottom cap, cylinder, top cap — 40 samples, pole to pole.
        for step in 0...40 {
            let y = -hl - r + Float(step) / 40 * (2 * (hl + r))
            let rho: Float
            if y < -hl { rho = sqrt(max(0, r * r - (y + hl) * (y + hl))) }
            else if y > hl { rho = sqrt(max(0, r * r - (y - hl) * (y - hl))) }
            else { rho = r }
            profile.append(SIMD3(rho, y, 0))
        }
        return lathedMesh(name: "capsule", rings: 24, profile: profile) { centroid in
            // The closest point on the axis segment — the local "center"
            // each face should point away from.
            SIMD3(0, min(max(centroid.y, -hl), hl), 0)
        }
    }

    /// A torus: major radius around Y (lying flat, RealityKit-style).
    private static func torus(majorRadius: Double, minorRadius: Double) -> MeshResource {
        let R = Float(majorRadius), r = Float(minorRadius)
        // Profile around the tube: (radius, y) pairs, v from 0 to 2π.
        var profile: [SIMD3<Float>] = []
        for step in 0..<32 {
            let v = Float(step) / 32 * 2 * .pi
            profile.append(SIMD3(R + r * cos(v), r * sin(v), 0))
        }
        return lathedMesh(name: "torus", rings: 32, profile: profile) { centroid in
            // The tube's ring center at this face's angle.
            let length = simd_length(SIMD2(centroid.x, centroid.z))
            if length < 1e-6 { return .zero }
            return SIMD3(centroid.x / length * R, 0, centroid.z / length * R)
        }
    }

    /// Triangles with flat normals, winding auto-fixed against `center`.
    private static func flatMesh(
        name: String, center: SIMD3<Float> = .zero, triangles: [[SIMD3<Float>]]
    ) -> MeshResource {
        flatMesh(name: name, triangles: triangles) { _ in center }
    }

    private static func flatMesh(
        name: String, triangles: [[SIMD3<Float>]], localCenter: (SIMD3<Float>) -> SIMD3<Float>
    ) -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for triangle in triangles {
            var a = triangle[0], b = triangle[1], c = triangle[2]
            var n = simd_normalize(simd_cross(b - a, c - a))
            let centroid = (a + b + c) / 3
            if simd_dot(n, centroid - localCenter(centroid)) < 0 {  // pointing inward: flip
                swap(&b, &c)
                n = -n
            }
            let base = UInt32(positions.count)
            positions.append(contentsOf: [a, b, c])
            normals.append(contentsOf: [n, n, n])
            indices.append(contentsOf: [base, base + 1, base + 2])
        }
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffer(positions)
        descriptor.normals = MeshBuffer(normals)
        descriptor.primitives = .triangles(indices)
        return (try? MeshResource.generate(from: [descriptor]))
            ?? MeshResource.generateBox(size: .one)
    }

    /// A square pyramid, centered: base at -h/2, apex at +h/2.
    private static func pyramid(baseX: Double, baseZ: Double, height: Double) -> [[SIMD3<Float>]] {
        let hx = Float(baseX / 2), hz = Float(baseZ / 2), h = Float(height / 2)
        let a = SIMD3(-hx, -h, -hz), b = SIMD3(hx, -h, -hz)
        let c = SIMD3(hx, -h, hz), d = SIMD3(-hx, -h, hz)
        let apex = SIMD3(0, h, 0)
        // Counter-clockwise seen from outside, as the spec's winding rule asks
        // (flatMesh would flip an inward face, but the source says what it means).
        return [
            [b, a, apex], [c, b, apex], [d, c, apex], [a, d, apex],  // sides
            [a, b, d], [b, c, d],                                     // base
        ]
    }

    /// A regular tetrahedron, vertices on the circumsphere.
    private static func tetrahedron(radius: Double) -> [[SIMD3<Float>]] {
        let r = Float(radius)
        let v = [
            SIMD3(1, 1, 1), SIMD3(1, -1, -1), SIMD3(-1, 1, -1), SIMD3(-1, -1, 1),
        ].map { simd_normalize($0) * r }
        return [
            [v[0], v[1], v[2]], [v[0], v[3], v[1]],
            [v[0], v[2], v[3]], [v[1], v[3], v[2]],
        ]
    }

    /// A regular icosahedron: the golden-ratio construction.
    private static func icosahedron(radius: Double) -> [[SIMD3<Float>]] {
        let r = Float(radius)
        let t = (1 + sqrt(5)) / 2
        let raw: [(Double, Double, Double)] = [
            (-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0),
            (0, -1, t), (0, 1, t), (0, -1, -t), (0, 1, -t),
            (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1),
        ]
        let v = raw.map { simd_normalize(SIMD3(Float($0.0), Float($0.1), Float($0.2))) * r }
        let faces = [
            [0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
            [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
            [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
            [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
        ]
        return faces.map { [v[$0[0]], v[$0[1]], v[$0[2]]] }
    }

    /// A ramp, as spec/world.md "The geometry of the shapes" states it: the
    /// right-triangle profile in XY — vertical face at -x (full height),
    /// base at -y, the slope down toward +x — extruded along Z. Its six
    /// vertices are (-x/2, ±y/2, ±z/2) and (+x/2, -y/2, ±z/2).
    private static func wedge(x: Double, y: Double, z: Double) -> [[SIMD3<Float>]] {
        let hx = Float(x / 2), hy = Float(y / 2), hz = Float(z / 2)
        let af = SIMD3(-hx, -hy, hz), bf = SIMD3(hx, -hy, hz), cf = SIMD3(-hx, hy, hz)
        let ab = SIMD3(-hx, -hy, -hz), bb = SIMD3(hx, -hy, -hz), cb = SIMD3(-hx, hy, -hz)
        return [
            [af, bf, cf],                   // front cap, z = +hz
            [bb, ab, cb],                   // back cap, z = -hz
            [ab, bb, bf], [ab, bf, af],     // bottom
            [ab, af, cf], [ab, cf, cb],     // the vertical face at -x
            [bf, bb, cb], [bf, cb, cf],     // the slope
        ]
    }

    /// The prism, as the spec states it: `sides` 3…8, `radius`
    /// the circumradius, axis +Y, cap vertex i at (r cos θ, ±h/2, -r sin θ)
    /// with θ = 2πi/sides — the first vertex on +X, the ring counter-clockwise
    /// seen from above — sides as quads, caps as fans from vertex 0, outward.
    private static func prism(sides: Int, radius: Double, height: Double) -> [[SIMD3<Float>]] {
        let n = min(8, max(3, sides))
        let hy = Float(height / 2)
        func ring(_ y: Float) -> [SIMD3<Float>] {
            (0..<n).map { i in
                let theta = 2 * Double.pi * Double(i) / Double(n)
                return SIMD3(Float(radius * cos(theta)), y, Float(-radius * sin(theta)))
            }
        }
        let top = ring(hy), bottom = ring(-hy)
        var triangles: [[SIMD3<Float>]] = []
        for i in 0..<n {
            let j = (i + 1) % n
            triangles.append([bottom[i], bottom[j], top[j]])
            triangles.append([bottom[i], top[j], top[i]])
        }
        for i in 1..<(n - 1) {
            triangles.append([top[0], top[i], top[i + 1]])
            triangles.append([bottom[0], bottom[i + 1], bottom[i]])
        }
        return triangles
    }

    // MARK: - Materials and colors

    /// A material as the document declares it, the schema's defaults where
    /// it is silent (a 0.8 grey, roughness 0.5, no metal) — no material at
    /// all reads as all defaults.
    static func material(_ def: MaterialDef?) -> any RealityKit.Material {
        let def = def ?? MaterialDef(json: .object([:]))
        let base = Self.srgb(def.color, fallback: [0.8, 0.8, 0.8])
        let opacity = Self.opacity(def)
        let culling: MaterialParameterTypes.FaceCulling = def.doubleSided == true ? .none : .back
        if def.unlit == true {
            var unlit = UnlitMaterial(color: base)
            if let opacity { unlit.blending = .transparent(opacity: .init(floatLiteral: opacity)) }
            unlit.faceCulling = culling
            return unlit
        }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: base)
        material.roughness = .init(floatLiteral: Float(def.roughness ?? 0.5))
        material.metallic = .init(floatLiteral: Float(def.metallic ?? 0))
        if let reflectance = def.reflectance {
            // Reflectance at normal incidence, 0.5 = 4%: the scale
            // RealityKit's specular takes too.
            material.specular = .init(floatLiteral: Float(reflectance))
        }
        if let e = def.emissive, e.count >= 3, max(e[0], e[1], e[2]) > 0 {
            // Linear, glowing above 1: the colour normalized, the excess
            // (and an alpha above 1, as the reference renderer reads it)
            // carried as intensity.
            let peak = max(e[0], e[1], e[2], 1)
            material.emissiveColor = .init(color: Self.linear(e[0] / peak, e[1] / peak, e[2] / peak))
            material.emissiveIntensity = Float(peak * max(e.count > 3 ? e[3] : 1, 1))
        }
        if let opacity { material.blending = .transparent(opacity: .init(floatLiteral: opacity)) }
        material.faceCulling = culling
        return material
    }

    /// The opacity a material blends at, or nil to draw it opaque — what
    /// the package says it draws (`drawnAlphaMode`: the declared mode, else
    /// blended below an alpha of 1). RealityKit blends one way only, so
    /// `add` and `multiply` draw blended, the nearest it has; a mask over a
    /// colour's single alpha is all or nothing.
    static func opacity(_ def: MaterialDef) -> Float? {
        let alpha = Float(min(max(def.alpha, 0), 1))
        switch def.drawnAlphaMode {
        case .opaque: return nil
        case .blend, .add, .multiply: return alpha
        case .mask(let cutoff): return def.alpha >= cutoff ? nil : 0
        }
    }

    /// An sRGB-encoded colour — the format's encoding for `color`, lights
    /// and the environment — its alpha left to the material's blending.
    static func srgb(_ components: [Double]?, fallback: [Double] = [1, 1, 1]) -> PlatformColor {
        let c = (components?.count ?? 0) >= 3 ? components! : fallback
        return PlatformColor(red: CGFloat(c[0]), green: CGFloat(c[1]), blue: CGFloat(c[2]), alpha: 1)
    }

    /// A linear colour — the format's encoding for `emissive`.
    static func linear(_ r: Double, _ g: Double, _ b: Double) -> PlatformColor {
        let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        let components: [CGFloat] = [CGFloat(r), CGFloat(g), CGFloat(b), 1]
        let color = CGColor(colorSpace: space, components: components)!
        #if os(macOS)
        return NSColor(cgColor: color) ?? .white
        #else
        return UIColor(cgColor: color)
        #endif
    }
}

extension Transform {
    /// A pose from the package — position, rotation, scale — in
    /// RealityKit's floats.
    init(_ pose: Pose) {
        self.init(
            scale: SIMD3<Float>(pose.scale),
            rotation: simd_quatf(vector: SIMD4<Float>(pose.rotation.vector)),
            translation: SIMD3<Float>(pose.position))
    }
}
