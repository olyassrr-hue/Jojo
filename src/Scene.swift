import SwiftUI
import SceneKit
import UIKit
import GLTFKit2
import simd

// Stage bounds shared by combat rules and the camera.
let stageMinX: Float = -3.5
let stageMaxX: Float = 3.5
let minGap: Float = 1.15

struct Chain: Codable { let leg: Bool; let bones: [String] }
struct Entry: Codable { let name, path: String; let minY, height, cx, cz, yaw: Float; let chains: [Chain]; let torsos: [[String]] }
let roster: [Entry] = {
    guard let u = Bundle.main.url(forResource: "roster", withExtension: "json", subdirectory: "GameModels"),
          let d = try? Data(contentsOf: u) else { return [] }
    return (try? JSONDecoder().decode([Entry].self, from: d)) ?? []
}()

/// Whole-model fallback for unrigged entries (Josuke, Avdol) and GLTF loading for rigged entries.
func modelNode(_ e: Entry) -> SCNNode {
    let holder = SCNNode()
    let url = Bundle.main.bundleURL.appendingPathComponent("GameModels/" + e.path)
    guard let asset = try? GLTFAsset(url: url, options: [:]),
          let scene = GLTFSCNSceneSource(asset: asset).defaultScene else {
        holder.geometry = SCNBox(width: 0.6, height: 2, length: 0.4, chamferRadius: 0.1)
        return holder
    }
    let inner = SCNNode()
    for n in scene.rootNode.childNodes { inner.addChildNode(n) }
    let s = 2 / max(e.height, 0.001)
    inner.scale = SCNVector3(s, s, s)
    inner.position = SCNVector3(-e.cx * s, -e.minY * s, -e.cz * s)
    tuneMaterials(inner)
    holder.addChildNode(inner)
    return holder
}

/// Compile-safe material tuning: keep existing normal maps crisp and add a shared
/// procedural roughness map where the material has a normal map but no roughness texture.
func tuneMaterials(_ node: SCNNode) {
    node.enumerateHierarchy { n, _ in
        guard let geometry = n.geometry else { return }
        for m in geometry.materials {
            if m.normal.contents != nil {
                m.normal.intensity = 0.85
                if m.roughness.contents == nil {
                    m.roughness.contents = roughnessMap
                    m.roughness.intensity = 0.6
                }
            }
        }
    }
}

/// Directions: [lead upper, lead fore, rear upper, rear fore, lead thigh, lead shin, rear thigh, rear shin]
/// Values: [torso pitch, twist, head pitch, crouch, step]
struct Pose {
    var d: [SIMD3<Float>]; var s: [Float]
    func mix(_ o: Pose, _ t: Float) -> Pose {
        let k = max(0, min(1, t))
        return Pose(d: zip(d, o.d).map { $0 + ($1 - $0) * k }, s: zip(s, o.s).map { $0 + ($1 - $0) * k })
    }
}

final class Rig {
    private struct Limb {
        let leg: Bool
        let side: Float
        let bones: [SCNNode]
        let maxAngles: [Float]
    }
    private let root: SCNNode
    private var limbs: [Limb] = []
    private var torsos: [[SCNNode?]] = []
    private var rest: [(node: SCNNode, q: simd_quatf, limit: Float)] = []
    private var prev: [simd_quatf] = []
    private var standNode: SCNNode?
    private var standRestPos = SIMD3<Float>.zero
    private var standBaseOffsetRoot = SIMD3<Float>.zero
    private var standSideSign: Float = -1
    private var standCurrentOffset = SIMD3<Float>.zero
    var limbCount: Int { limbs.count }

    init(_ root: SCNNode, _ e: Entry) {
        self.root = root
        // Sanitized lookup: glTF names keep "." on disk but GLTFKit2 renames "." to "_" on device.
        func find(_ n: String) -> SCNNode? {
            if n.isEmpty { return nil }
            if let x = root.childNode(withName: n, recursively: true) { return x }
            let s = n.replacingOccurrences(of: ".", with: "_")
            if let x = root.childNode(withName: s, recursively: true) { return x }
            var hit: SCNNode?
            root.enumerateChildNodes { node, stop in
                if let nm = node.name, nm == n || nm.replacingOccurrences(of: ".", with: "_") == s {
                    hit = node; stop.pointee = true
                }
            }
            return hit
        }
        func armature(for bone: SCNNode) -> SCNNode? {
            var cur: SCNNode? = bone
            while let n = cur {
                if let p = n.parent {
                    let pn = (p.name ?? "").lowercased()
                    if pn == "gltf_scenerootnode" || pn == "rootnode" || p === root { return n }
                }
                cur = n.parent
            }
            return nil
        }

        // Group chains and torsos by their own armature so a Stand never inherits the user's origin X.
        var foundChains: [(chain: Chain, bones: [SCNNode], arm: SCNNode?, pos: SIMD3<Float>)] = []
        var centerSum: [ObjectIdentifier: SIMD3<Float>] = [:]
        var centerCount: [ObjectIdentifier: Int] = [:]
        var armOrder: [SCNNode] = []
        func recordArm(_ arm: SCNNode?, _ pos: SIMD3<Float>) {
            guard let arm = arm else { return }
            let id = ObjectIdentifier(arm)
            if centerSum[id] == nil { armOrder.append(arm) }
            centerSum[id, default: .zero] += pos
            centerCount[id, default: 0] += 1
        }
        torsos = e.torsos.map { group in
            let found = group.map(find)
            let arr: [SCNNode?] = (0..<4).map { $0 < found.count ? found[$0] : nil }
            for node in arr {
                if let b = node {
                    recordArm(armature(for: b), root.simdConvertPosition(b.simdWorldPosition, from: nil))
                }
            }
            return arr
        }
        for c in e.chains {
            let b = c.bones.compactMap(find)
            guard b.count == 3 else { continue }
            let pos = root.simdConvertPosition(b[0].simdWorldPosition, from: nil)
            let arm = armature(for: b[0])
            foundChains.append((c, b, arm, pos))
            if let arm = arm, centerCount[ObjectIdentifier(arm)] == nil { recordArm(arm, pos) }
        }
        var items: [(SCNNode, Float)] = []
        var seen = Set<ObjectIdentifier>()
        func add(_ n: SCNNode?, _ limit: Float) {
            guard let n = n else { return }
            let id = ObjectIdentifier(n)
            guard !seen.contains(id) else { return }
            seen.insert(id)
            items.append((n, limit))
        }
        for item in foundChains {
            let centerX: Float
            if let arm = item.arm, let sum = centerSum[ObjectIdentifier(arm)], let count = centerCount[ObjectIdentifier(arm)], count > 0 {
                centerX = sum.x / Float(count)
            } else {
                centerX = 0
            }
            let side: Float = (item.pos.x - centerX) < 0 ? -1 : 1
            let upperName = (item.bones[0].name ?? "").lowercased()
            let midName = (item.bones[1].name ?? "").lowercased()
            let upperMax: Float = item.chain.leg ? 0.85 : (upperName.contains("shoulder") ? 0.82 : 1.08)
            let midMax: Float = item.chain.leg ? 0.88 : (midName.contains("elbow") ? 0.78 : 0.98)
            limbs.append(Limb(leg: item.chain.leg, side: side, bones: item.bones, maxAngles: [upperMax, midMax]))
            add(item.bones[0], upperMax)
            add(item.bones[1], midMax)
        }
        for t in torsos {
            add(t[0], 0.38)
            add(t[1], 0.38)
            add(t[2], 0.42)
            add(t[3], 0.42)
        }
        rest = items.map { ($0.0, $0.0.simdOrientation, $0.1) }
        prev = rest.map { _ in simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0)) }

        // Paired Stand armature: clean user-vs-Stand silhouette separation.
        if armOrder.count >= 2 {
            let standKeywords = ["warudo", "crimson", "d4c", "hando", "armature_001"]
            let pickedStand = armOrder.first { arm in
                let name = (arm.name ?? "").lowercased()
                return standKeywords.contains { name.contains($0) }
            } ?? armOrder[1]
            let pickedUser = armOrder.first { $0 !== pickedStand } ?? armOrder[0]
            standNode = pickedStand
            standRestPos = pickedStand.simdPosition
            let sId = ObjectIdentifier(pickedStand)
            let uId = ObjectIdentifier(pickedUser)
            let sCenter = (centerSum[sId] ?? .zero) / Float(max(1, centerCount[sId] ?? 1))
            let uCenter = (centerSum[uId] ?? .zero) / Float(max(1, centerCount[uId] ?? 1))
            let diff = sCenter - uCenter
            standSideSign = diff.x >= 0 ? 1 : -1
            let minLateral: Float = 0.88
            let extraLateral = max(Float(0), minLateral - abs(diff.x))
            let dx = standSideSign * extraLateral
            let dz = min(0.08, max(-0.45, -0.22 - diff.z))
            standBaseOffsetRoot = SIMD3<Float>(dx, 0.12, dz)
            standCurrentOffset = standBaseOffsetRoot
            applyStandOffset(standCurrentOffset)
        }
    }

    private func applyStandOffset(_ offsetInRoot: SIMD3<Float>) {
        guard let stand = standNode, let parent = stand.parent else { return }
        let localDelta = parent.simdConvertVector(offsetInRoot, from: root)
        stand.simdPosition = standRestPos + localDelta
    }

    /// Stands hover beside the user and flare forward on strikes and barrages.
    func updateStandOffset(attacking: Bool, rush: Bool, time: Float) {
        guard standNode != nil else { return }
        let hoverFreq: Float = rush ? 18 : 3.2
        let hoverAmp: Float = rush ? 0.025 : 0.045
        let forwardPush: Float = rush ? 0.30 : attacking ? 0.22 : 0
        let sideFlare: Float = attacking ? standSideSign * 0.12 : 0
        let goal = standBaseOffsetRoot + SIMD3<Float>(sideFlare, sin(time * hoverFreq) * hoverAmp, forwardPush)
        standCurrentOffset += (goal - standCurrentOffset) * 0.16
        applyStandOffset(standCurrentOffset)
    }

    private func turn(_ bone: SCNNode, _ q: simd_quatf) {
        let r = root.simdWorldOrientation
        bone.simdWorldOrientation = r * q * r.inverse * bone.simdWorldOrientation
    }

    private static func clampDelta(_ q: simd_quatf, _ limit: Float) -> simd_quatf {
        var qq = q
        if qq.real < 0 { qq = simd_quatf(vector: -qq.vector) }
        let r = max(-1, min(1, qq.real))
        let angle = 2 * acos(r)
        guard angle > limit else { return q }
        let s = sin(angle / 2)
        guard s > 0.0001 else { return q }
        return simd_quatf(angle: limit, axis: qq.imag / s)
    }

    func apply(_ p: Pose, time: Float = 0, blend: Float = 0.62) {
        for r in rest { r.node.simdOrientation = r.q }
        let axisX = SIMD3<Float>(1, 0, 0), axisY = SIMD3<Float>(0, 1, 0)
        // Pose-level torso and head envelopes: hurt, dizzy and K.O. can never fold the spine.
        let spinePitch = min(0.28, max(-0.24, p.s[0]))
        let spineTwist = min(0.34, max(-0.34, p.s[1]))
        let headPitch = min(0.24, max(-0.26, p.s[2]))
        let headYaw = min(0.30, max(-0.30, -spineTwist * 0.65))
        for t in torsos {
            let spineCount = (t[0] != nil ? 1 : 0) + (t[1] != nil ? 1 : 0)
            let share: Float = spineCount >= 2 ? 0.5 : 0.72
            let qSpine = simd_quatf(angle: spineTwist * share, axis: axisY) * simd_quatf(angle: spinePitch * share, axis: axisX)
            for i in 0..<2 { if let b = t[i] { turn(b, qSpine) } }
            if let b = t[3] ?? t[2] {
                turn(b, simd_quatf(angle: headPitch, axis: axisX) * simd_quatf(angle: headYaw, axis: axisY))
            }
        }
        for limb in limbs {
            let first = (limb.leg ? 4 : 0) + (limb.side > 0 ? 0 : 2)
            for i in 0..<2 {
                var want = p.d[first + i]; want.x *= limb.side
                let a = root.simdConvertPosition(limb.bones[i].simdWorldPosition, from: nil)
                let b = root.simdConvertPosition(limb.bones[i + 1].simdWorldPosition, from: nil)
                if simd_length(b - a) > 0.001 && simd_length(want) > 0.001 {
                    turn(limb.bones[i], simd_quatf(from: simd_normalize(b - a), to: simd_normalize(want)))
                }
            }
        }
        // Read target local rotations, clamp to bone envelopes and slerp toward them for blend-in/out.
        var targets: [simd_quatf] = []
        targets.reserveCapacity(rest.count)
        for r in rest { targets.append(r.q.inverse * r.node.simdOrientation) }
        let t = max(0.05, min(1, blend))
        for i in rest.indices {
            let clamped = Rig.clampDelta(targets[i], rest[i].limit)
            var sm = simd_slerp(prev[i], clamped, t)
            if simd_dot(sm.vector, prev[i].vector) < 0 { sm = simd_quatf(vector: -sm.vector) }
            prev[i] = sm
            rest[i].node.simdOrientation = rest[i].q * sm
        }
    }
}

@discardableResult
func put(_ parent: SCNNode, _ g: SCNGeometry, _ color: UIColor, _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
    g.firstMaterial?.diffuse.contents = color
    let n = SCNNode(geometry: g); n.position = SCNVector3(x, y, z); parent.addChildNode(n)
    return n
}
@discardableResult
func putMat(_ parent: SCNNode, _ g: SCNGeometry, _ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
    g.materials = [m]
    let n = SCNNode(geometry: g); n.position = SCNVector3(x, y, z); parent.addChildNode(n)
    return n
}
func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat) -> SCNBox { SCNBox(width: w, height: h, length: l, chamferRadius: 0.03) }

func paint(_ size: CGSize, _ draw: (CGContext) -> Void) -> UIImage {
    UIGraphicsImageRenderer(size: size).image { draw($0.cgContext) }
}
let skyImage = paint(CGSize(width: 256, height: 512)) { c in
    let colors = [UIColor(red: 0.05, green: 0.04, blue: 0.2, alpha: 1), UIColor(red: 0.55, green: 0.1, blue: 0.45, alpha: 1),
                  UIColor(red: 1, green: 0.62, blue: 0.22, alpha: 1)].map { $0.cgColor }
    if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.34, 0.55]) {
        c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 512), options: .drawsAfterEndLocation)
    }
}
let stoneImage = paint(CGSize(width: 128, height: 128)) { c in
    UIColor(red: 0.6, green: 0.45, blue: 0.3, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
    for _ in 0..<900 {
        UIColor(white: .random(in: 0...1), alpha: 0.12).setFill()
        c.fill(CGRect(x: .random(in: 0...126), y: .random(in: 0...126), width: .random(in: 1...4), height: .random(in: 1...3)))
    }
    UIColor(white: 0.1, alpha: 0.6).setStroke(); c.setLineWidth(3); c.stroke(CGRect(x: 0, y: 0, width: 128, height: 128))
    c.setLineWidth(1); c.move(to: CGPoint(x: 20, y: 0)); c.addLine(to: CGPoint(x: 48, y: 40)); c.addLine(to: CGPoint(x: 40, y: 70)); c.strokePath()
}
let stoneNormal: UIImage = paint(CGSize(width: 128, height: 128)) { c in
    UIColor(red: 0.5, green: 0.5, blue: 1, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
    for _ in 0..<500 {
        UIColor(red: .random(in: 0.35...0.65), green: .random(in: 0.35...0.68), blue: .random(in: 0.85...1), alpha: 0.5).setFill()
        c.fill(CGRect(x: .random(in: 0...124), y: .random(in: 0...124), width: .random(in: 2...8), height: .random(in: 2...8)))
    }
}
let roughnessMap: UIImage = paint(CGSize(width: 64, height: 64)) { c in
    UIColor(white: 0.58, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    for _ in 0..<400 {
        UIColor(white: .random(in: 0.35...0.85), alpha: 0.35).setFill()
        c.fill(CGRect(x: .random(in: 0...62), y: .random(in: 0...62), width: .random(in: 1...5), height: .random(in: 1...5)))
    }
}
let shadowImage: UIImage = paint(CGSize(width: 128, height: 128)) { c in
    let colors = [UIColor(white: 0, alpha: 0.85).cgColor, UIColor(white: 0, alpha: 0.5).cgColor, UIColor(white: 0, alpha: 0).cgColor]
    if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.55, 1]) {
        c.drawRadialGradient(g, startCenter: CGPoint(x: 64, y: 64), startRadius: 0, endCenter: CGPoint(x: 64, y: 64), endRadius: 64, options: [])
    }
}
func contactShadow() -> SCNNode {
    let plane = SCNPlane(width: 1.7, height: 1.7)
    let m = SCNMaterial()
    m.diffuse.contents = shadowImage
    m.lightingModel = .constant
    m.writesToDepthBuffer = false
    m.blendMode = .alpha
    plane.firstMaterial = m
    let n = SCNNode(geometry: plane)
    n.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
    n.position = SCNVector3(0, 0.012, 0)
    return n
}

func embers(_ color: UIColor, _ rate: CGFloat) -> SCNParticleSystem {
    let p = SCNParticleSystem()
    p.birthRate = rate; p.particleLifeSpan = 4; p.particleSize = 0.025; p.particleColor = color
    p.emitterShape = SCNBox(width: 10, height: 0.2, length: 5, chamferRadius: 0)
    p.emittingDirection = SCNVector3(0, 1, 0); p.particleVelocity = 0.5; p.spreadingAngle = 30
    p.blendMode = .additive; p.isLightingEnabled = false
    return p
}

/// Sunset stone plaza. Framed for wide landscape combat with clear boundary walls.
func stage() -> (SCNScene, SCNNode) {
    let scene = SCNScene(), root = scene.rootNode
    let sky = UIColor(red: 0.5, green: 0.18, blue: 0.36, alpha: 1)
    scene.background.contents = skyImage
    root.addParticleSystem(embers(.orange, 30))
    scene.fogColor = sky; scene.fogStartDistance = 15; scene.fogEndDistance = 48
    func lamp(_ type: SCNLight.LightType, _ color: UIColor, _ power: CGFloat, _ x: Float, _ y: Float) {
        let n = SCNNode(); n.light = SCNLight()
        n.light?.type = type; n.light?.color = color; n.light?.intensity = power
        n.eulerAngles = SCNVector3(x, y, 0); root.addChildNode(n)
    }
    lamp(.ambient, .white, 320, 0, 0)
    lamp(.directional, UIColor(red: 1, green: 0.82, blue: 0.6, alpha: 1), 1100, -0.85, 0.45)   // warm key
    lamp(.directional, UIColor(red: 1, green: 0.3, blue: 0.75, alpha: 1), 760, -0.35, 2.6)    // magenta rim
    lamp(.directional, UIColor(red: 0.55, green: 0.7, blue: 1, alpha: 1), 400, -0.25, -1.9)   // cool fill

    // Sky dome (viewed from inside, no shader modifiers).
    let domeGeo = SCNSphere(radius: 60)
    domeGeo.segmentCount = 24
    let domeMat = SCNMaterial()
    domeMat.diffuse.contents = skyImage
    domeMat.lightingModel = .constant
    domeMat.cullMode = .front
    domeMat.isDoubleSided = false
    domeGeo.materials = [domeMat]
    let dome = SCNNode(geometry: domeGeo)
    domeNode(dome)
    root.addChildNode(dome)

    // Stone materials.
    let stone = SCNMaterial()
    stone.diffuse.contents = stoneImage
    stone.normal.contents = stoneNormal
    stone.normal.intensity = 0.9
    stone.roughness.contents = roughnessMap
    stone.roughness.intensity = 0.8
    stone.lightingModel = .physicallyBased
    let wallMat = SCNMaterial()
    wallMat.diffuse.contents = stoneImage
    wallMat.normal.contents = stoneNormal
    wallMat.normal.intensity = 0.9
    wallMat.roughness.contents = roughnessMap
    wallMat.lightingModel = .physicallyBased
    let rimMat = SCNMaterial()
    rimMat.diffuse.contents = UIColor(red: 1, green: 0.74, blue: 0.25, alpha: 1)
    rimMat.lightingModel = .constant

    // Floor tiles.
    for i in -7...7 {
        for k in -6...5 { putMat(root, box(1, 0.1, 1), stone, Float(i), -0.05, Float(k)) }
    }
    // Back pillars and lintel.
    for x in [-6, -2, 2, 6] as [Float] {
        for (g, y) in [(SCNCylinder(radius: 0.32, height: 4) as SCNGeometry, 2), (box(1, 0.3, 1), 4.1), (box(1, 0.3, 1), 0.15)] as [(SCNGeometry, Float)] {
            putMat(root, g, stone, x, y, -4.5)
        }
    }
    putMat(root, box(13, 0.4, 0.8), stone, 0, 4.45, -4.5)

    // Stage boundary walls: unmistakable corner pushback edges with gold rims.
    let edges: [(wall: Float, line: Float)] = [(stageMinX - 0.55, stageMinX + 0.05), (stageMaxX + 0.55, stageMaxX - 0.05)]
    for e in edges {
        let wall = SCNBox(width: 0.35, height: 0.95, length: 6.4, chamferRadius: 0.04)
        putMat(root, wall, wallMat, e.wall, 0.475, -0.9)
        let rim = SCNBox(width: 0.44, height: 0.08, length: 6.5, chamferRadius: 0.02)
        putMat(root, rim, rimMat, e.wall, 0.99, -0.9)
        let strip = SCNBox(width: 0.1, height: 0.025, length: 7, chamferRadius: 0)
        putMat(root, strip, rimMat, e.line, 0.02, 0)
    }

    // Far skyline and pyramids.
    let far = UIColor(red: 0.16, green: 0.05, blue: 0.2, alpha: 1)
    for i in -8...8 {
        let h = CGFloat.random(in: 1...3.5), x = Float(i) * 1.7
        put(root, box(1.3, h, 1), far, x, Float(h) / 2, -13)
        if i % 3 == 0 { put(root, SCNSphere(radius: 0.6), far, x, Float(h), -13) }
    }
    for x in [-4.2, 4.2] as [Float] { putMat(root, box(0.3, 0.8, 3), stone, x, 0.4, -0.5) }
    for x in [-14, -3, 9] as [Float] {
        put(root, SCNPyramid(width: 9, height: 6, length: 9), far, x, 0, -22)
    }
    let sun = put(root, SCNSphere(radius: 3), .orange, 6, 9, -32)
    sun.geometry?.firstMaterial?.lightingModel = .constant

    let camera = SCNNode(); camera.camera = SCNCamera()
    camera.camera?.projectionDirection = .horizontal
    camera.camera?.fieldOfView = 56
    camera.camera?.zNear = 0.1
    camera.camera?.zFar = 140
    camera.position = SCNVector3(0, 1.55, 6.2)
    camera.look(at: SCNVector3(0, 1.02, 0))
    root.addChildNode(camera)
    return (scene, camera)
}

private func domeNode(_ n: SCNNode) {
    n.eulerAngles = SCNVector3(0, 0.6, 0.25)
    n.renderingOrder = -10
    if let m = n.geometry?.firstMaterial { m.writesToDepthBuffer = false }
}
