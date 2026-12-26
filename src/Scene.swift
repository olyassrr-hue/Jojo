import SwiftUI
import SceneKit
import GLTFKit2

struct Chain: Codable { let leg: Bool; let bones: [String] }
struct Entry: Codable { let name, path: String; let minY, height, cx, cz, yaw: Float; let chains: [Chain]; let torsos: [[String]] }
let roster: [Entry] = {
    guard let u = Bundle.main.url(forResource: "roster", withExtension: "json", subdirectory: "GameModels"),
          let d = try? Data(contentsOf: u) else { return [] }
    return (try? JSONDecoder().decode([Entry].self, from: d)) ?? []
}()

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
    holder.addChildNode(inner)
    return holder
}

/// Directions: [lead upper, lead fore, rear upper, rear fore, lead thigh, lead shin, rear thigh, rear shin]
/// Values: [torso pitch, twist, head pitch, crouch, step]
struct Pose {
    var d: [SIMD3<Float>]; var s: [Float]
    func mix(_ o: Pose, _ t: Float) -> Pose {
        Pose(d: zip(d, o.d).map { $0 + ($1 - $0) * t }, s: zip(s, o.s).map { $0 + ($1 - $0) * t })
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
    private var rest: [(SCNNode, simd_quatf)] = []
    private var standNode: SCNNode?
    private var standRestPos = SIMD3<Float>.zero
    private var standBaseOffsetRoot = SIMD3<Float>.zero
    private var standSideSign: Float = -1
    private var standCurrentOffset = SIMD3<Float>.zero
    var limbCount: Int { limbs.count }

    init(_ root: SCNNode, _ e: Entry) {
        self.root = root
        func find(_ n: String) -> SCNNode? { n.isEmpty ? nil : root.childNode(withName: n, recursively: true) }
        func armature(for bone: SCNNode) -> SCNNode? {
            var cur: SCNNode? = bone
            while let n = cur {
                if let p = n.parent {
                    let pn = (p.name ?? "").lowercased()
                    if pn == "gltf_scenerootnode" || pn == "rootnode" || p === root {
                        return n
                    }
                }
                cur = n.parent
            }
            return nil
        }

        // Group chains and torsos by their own armature so Stands never inherit user-origin X.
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
            let nodes = group.map(find)
            for node in nodes {
                if let b = node {
                    let pos = root.simdConvertPosition(b.simdWorldPosition, from: nil)
                    recordArm(armature(for: b), pos)
                }
            }
            return nodes
        }

        for c in e.chains {
            let b = c.bones.compactMap(find)
            guard b.count == 3 else { continue }
            let pos = root.simdConvertPosition(b[0].simdWorldPosition, from: nil)
            let arm = armature(for: b[0])
            foundChains.append((c, b, arm, pos))
            if let arm = arm, centerCount[ObjectIdentifier(arm)] == nil {
                recordArm(arm, pos)
            }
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
            let upperMax: Float
            let midMax: Float
            if item.chain.leg {
                upperMax = 0.85
                midMax = 0.88
            } else {
                // Tighten Dio/The World shoulder/elbow envelopes so limbs never clip into face or torso.
                upperMax = upperName.contains("shoulder") ? 0.82 : 1.08
                midMax = midName.contains("elbow") ? 0.78 : 0.98
            }
            limbs.append(Limb(leg: item.chain.leg, side: side, bones: item.bones, maxAngles: [upperMax, midMax]))
        }

        // Identify paired Stand armature for clean user-vs-Stand silhouette separation.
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

            // Ensure at least ~0.88 units of lateral separation in normalized fighter space (height = 2.0).
            let minLateral: Float = 0.88
            let extraLateral = max(Float(0), minLateral - abs(diff.x))
            let dx = standSideSign * extraLateral
            let dy: Float = 0.12
            // Keep Stand behind/flanking the user silhouette at idle (pulls forward-offset Stands back).
            let targetZ: Float = -0.22
            let dz = clampScalar(targetZ - diff.z, -0.45, 0.08)
            standBaseOffsetRoot = SIMD3<Float>(dx, dy, dz)
            standCurrentOffset = standBaseOffsetRoot
            applyStandOffset(standCurrentOffset)
        }

        let all = limbs.flatMap { $0.bones } + torsos.flatMap { $0 }.compactMap { $0 }
        rest = all.map { ($0, $0.simdOrientation) }
    }

    private func clampScalar(_ val: Float, _ lo: Float, _ hi: Float) -> Float {
        min(hi, max(lo, val))
    }

    private func clampAngle(_ q: simd_quatf, maxAngle: Float) -> simd_quatf {
        let u = simd_normalize(q.real < 0 ? simd_quatf(vector: -q.vector) : q)
        let w = clampScalar(u.real, -1, 1)
        let angle = Float(2) * acos(w)
        guard angle > maxAngle, angle > 0.0001 else { return u }
        let sinHalf = sqrt(max(Float(0), Float(1) - w * w))
        guard sinHalf > 0.0001 else { return simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0)) }
        let axis = u.imag / sinHalf
        return simd_quatf(angle: maxAngle, axis: axis)
    }

    private func applyStandOffset(_ offsetInRoot: SIMD3<Float>) {
        guard let stand = standNode, let parent = stand.parent else { return }
        let localDelta = parent.simdConvertVector(offsetInRoot, from: root)
        stand.simdPosition = standRestPos + localDelta
    }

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

    func apply(_ p: Pose) {
        for (bone, q) in rest { bone.simdOrientation = q }
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0)
        // Clamp torso and head lean envelopes so hitstun/hurt poses never fold Valentine or other rigs.
        let spinePitch = clampScalar(p.s[0], -0.24, 0.28)
        let spineTwist = clampScalar(p.s[1], -0.34, 0.34)
        let headPitch = clampScalar(p.s[2], -0.26, 0.24)
        let headYaw = clampScalar(-spineTwist * 0.65, -0.30, 0.30)

        for t in torsos {
            let spineCount = (t[0] != nil ? 1 : 0) + (t[1] != nil ? 1 : 0)
            let share: Float = spineCount >= 2 ? 0.5 : 0.72
            let qSpine = clampAngle(simd_quatf(angle: spineTwist * share, axis: y) * simd_quatf(angle: spinePitch * share, axis: x), maxAngle: 0.38)
            for i in 0..<2 { if let b = t[i] { turn(b, qSpine) } }
            if let b = t[3] ?? t[2] {
                let qHead = clampAngle(simd_quatf(angle: headPitch, axis: x) * simd_quatf(angle: headYaw, axis: y), maxAngle: 0.42)
                turn(b, qHead)
            }
        }
        for limb in limbs {
            let first = (limb.leg ? 4 : 0) + (limb.side > 0 ? 0 : 2)
            for i in 0..<2 {
                var want = p.d[first + i]
                want.x *= limb.side
                let a = root.simdConvertPosition(limb.bones[i].simdWorldPosition, from: nil)
                let b = root.simdConvertPosition(limb.bones[i + 1].simdWorldPosition, from: nil)
                if simd_length(b - a) > 0.001 && simd_length(want) > 0.001 {
                    let raw = simd_quatf(from: simd_normalize(b - a), to: simd_normalize(want))
                    turn(limb.bones[i], clampAngle(raw, maxAngle: limb.maxAngles[i]))
                }
            }
        }
    }
}

@discardableResult
func put(_ parent: SCNNode, _ g: SCNGeometry, _ color: UIColor, _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
    g.firstMaterial?.diffuse.contents = color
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
func embers(_ color: UIColor, _ rate: CGFloat) -> SCNParticleSystem {
    let p = SCNParticleSystem()
    p.birthRate = rate; p.particleLifeSpan = 4; p.particleSize = 0.025; p.particleColor = color
    p.emitterShape = SCNBox(width: 10, height: 0.2, length: 5, chamferRadius: 0)
    p.emittingDirection = SCNVector3(0, 1, 0); p.particleVelocity = 0.5; p.spreadingAngle = 30
    p.blendMode = .additive; p.isLightingEnabled = false
    return p
}

/// Cairo-inspired plaza at dusk.
func stage() -> (SCNScene, SCNNode) {
    let scene = SCNScene(), root = scene.rootNode
    let sky = UIColor(red: 0.5, green: 0.18, blue: 0.36, alpha: 1)
    scene.background.contents = skyImage
    root.addParticleSystem(embers(.orange, 30))
    scene.fogColor = sky; scene.fogStartDistance = 14; scene.fogEndDistance = 45
    func lamp(_ type: SCNLight.LightType, _ color: UIColor, _ power: CGFloat, _ x: Float, _ y: Float) {
        let n = SCNNode(); n.light = SCNLight()
        n.light?.type = type; n.light?.color = color; n.light?.intensity = power
        n.eulerAngles = SCNVector3(x, y, 0); root.addChildNode(n)
    }
    lamp(.ambient, .white, 380, 0, 0)
    lamp(.directional, UIColor(red: 1, green: 0.82, blue: 0.6, alpha: 1), 1000, -0.7, 0.5)
    lamp(.directional, .magenta, 800, -0.4, 2.7)
    for i in -7...7 {
        for k in -6...5 { put(root, box(1, 0.1, 1), .white, Float(i), -0.05, Float(k)).geometry?.firstMaterial?.diffuse.contents = stoneImage }
    }
    for x in [-6, -2, 2, 6] as [Float] {
        for (g, y) in [(SCNCylinder(radius: 0.32, height: 4) as SCNGeometry, 2), (box(1, 0.3, 1), 4.1), (box(1, 0.3, 1), 0.15)] as [(SCNGeometry, Float)] {
            put(root, g, .white, x, y, -4.5).geometry?.firstMaterial?.diffuse.contents = stoneImage
        }
    }
    put(root, box(13, 0.4, 0.8), .white, 0, 4.45, -4.5).geometry?.firstMaterial?.diffuse.contents = stoneImage
    let far = UIColor(red: 0.16, green: 0.05, blue: 0.2, alpha: 1)
    for i in -8...8 {
        let h = CGFloat.random(in: 1...3.5), x = Float(i) * 1.7
        put(root, box(1.3, h, 1), far, x, Float(h) / 2, -13)
        if i % 3 == 0 { put(root, SCNSphere(radius: 0.6), far, x, Float(h), -13) }
    }
    // Clean low stone corner walls matching the fighter arena bounds (±3.65).
    for x in [-4.35, 4.35] as [Float] {
        put(root, box(0.35, 1.15, 3.6), .white, x, 0.575, -0.6).geometry?.firstMaterial?.diffuse.contents = stoneImage
        put(root, box(0.46, 0.16, 3.72), .white, x, 1.2, -0.6).geometry?.firstMaterial?.diffuse.contents = stoneImage
    }
    for x in [-14, -3, 9] as [Float] {
        put(root, SCNPyramid(width: 9, height: 6, length: 9), far, x, 0, -22)
    }
    let sun = put(root, SCNSphere(radius: 3), .orange, 6, 9, -32)
    sun.geometry?.firstMaterial?.lightingModel = .constant
    let camera = SCNNode(); camera.camera = SCNCamera()
    camera.camera?.projectionDirection = .vertical
    camera.camera?.fieldOfView = 44
    camera.camera?.zNear = 0.2
    camera.camera?.zFar = 100
    camera.position = SCNVector3(1.1, 1.35, 5.6)
    camera.look(at: SCNVector3(0, 1.05, 0))
    root.addChildNode(camera)
    return (scene, camera)
}
