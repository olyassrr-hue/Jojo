import SwiftUI
import SceneKit
import GLTFKit2

struct Chain: Codable { let leg: Bool; let bones: [String] }
struct Entry: Codable { let name, path: String; let minY, height, cx, cz, yaw: Float; let chains: [Chain]; let spines: [String] }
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

/// Aims real arm, leg and spine bones in the fighter's own space (+Z forward), whatever the rig's axes.
final class Rig {
    private let root: SCNNode
    private var limbs: [(leg: Bool, side: Float, bones: [SCNNode], rest: [simd_quatf])] = []
    private var spines: [(SCNNode, simd_quatf)] = []
    private var current: [Int: SIMD3<Float>] = [:]

    init(_ root: SCNNode, _ e: Entry) {
        self.root = root
        for c in e.chains {
            let b = c.bones.compactMap { root.childNode(withName: $0, recursively: true) }
            guard b.count == c.bones.count, b.count > 1 else { continue }
            let x = root.simdConvertPosition(b[0].simdWorldPosition, from: nil).x
            limbs.append((c.leg, x < 0 ? -1 : 1, b, b.map { $0.simdOrientation }))
        }
        for name in e.spines {
            if let n = root.childNode(withName: name, recursively: true) { spines.append((n, n.simdOrientation)) }
        }
    }

    private func turn(_ bone: SCNNode, _ q: simd_quatf) {
        let r = root.simdWorldOrientation
        bone.simdWorldOrientation = r * q * r.inverse * bone.simdWorldOrientation
    }

    /// dirs(isLeg, side) gives one direction per segment.
    func pose(twist: Float, speed: Float, _ dirs: (Bool, Float) -> [SIMD3<Float>]) {
        for (bone, rest) in spines {
            bone.simdOrientation = rest
            turn(bone, simd_quatf(angle: twist, axis: SIMD3<Float>(0, 1, 0)))
        }
        for (i, limb) in limbs.enumerated() {
            for (b, q) in zip(limb.bones, limb.rest) { b.simdOrientation = q }
            let want = dirs(limb.leg, limb.side)
            for s in 0..<(limb.bones.count - 1) {
                let key = i * 4 + s
                let target = simd_normalize(want[min(s, want.count - 1)])
                let old = current[key] ?? target
                let dir = simd_normalize(old + (target - old) * speed)
                current[key] = dir
                let a = root.simdConvertPosition(limb.bones[s].simdWorldPosition, from: nil)
                let b = root.simdConvertPosition(limb.bones[s + 1].simdWorldPosition, from: nil)
                if simd_length(b - a) > 0.001 { turn(limb.bones[s], simd_quatf(from: simd_normalize(b - a), to: dir)) }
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

/// Cairo-inspired plaza at dusk.
func stage() -> (SCNScene, SCNNode) {
    let scene = SCNScene(), root = scene.rootNode
    let sky = UIColor(red: 0.28, green: 0.1, blue: 0.3, alpha: 1)
    scene.background.contents = sky
    scene.fogColor = sky; scene.fogStartDistance = 14; scene.fogEndDistance = 45
    func lamp(_ type: SCNLight.LightType, _ color: UIColor, _ power: CGFloat, _ x: Float, _ y: Float) {
        let n = SCNNode(); n.light = SCNLight()
        n.light?.type = type; n.light?.color = color; n.light?.intensity = power
        n.eulerAngles = SCNVector3(x, y, 0); root.addChildNode(n)
    }
    lamp(.ambient, .white, 380, 0, 0)
    lamp(.directional, UIColor(red: 1, green: 0.82, blue: 0.6, alpha: 1), 1000, -0.7, 0.5)
    lamp(.directional, .cyan, 800, -0.4, 2.7)
    let tiles = SCNNode()
    for i in -7...7 {
        for k in -6...5 {
            let shade: CGFloat = (i + k) % 2 == 0 ? 0.46 : 0.37
            put(tiles, box(0.97, 0.1, 0.97), UIColor(red: shade, green: shade * 0.82, blue: shade * 0.62, alpha: 1), Float(i), -0.05, Float(k))
        }
    }
    root.addChildNode(tiles)
    let stone = UIColor(red: 0.62, green: 0.48, blue: 0.32, alpha: 1)
    for x in [-6, -2, 2, 6] as [Float] {
        put(root, SCNCylinder(radius: 0.35, height: 4), stone, x, 2, -4.5)
        put(root, box(1.1, 0.3, 1), stone, x, 4.1, -4.5)
    }
    put(root, box(13, 0.4, 0.8), stone, 0, 4.45, -4.5)
    for x in [-4.2, 4.2] as [Float] { put(root, box(0.3, 0.8, 3), stone, x, 0.4, -0.5) }
    for x in [-14, -3, 9] as [Float] {
        put(root, SCNPyramid(width: 9, height: 6, length: 9), .brown, x, 0, -25)
    }
    let sun = put(root, SCNSphere(radius: 3), .orange, 6, 9, -32)
    sun.geometry?.firstMaterial?.lightingModel = .constant
    let camera = SCNNode(); camera.camera = SCNCamera()
    camera.camera?.projectionDirection = .horizontal
    camera.camera?.fieldOfView = 45
    camera.camera?.zFar = 100
    camera.position = SCNVector3(1.8, 1, 6)
    camera.look(at: SCNVector3(0, 1.2, 0))
    root.addChildNode(camera)
    return (scene, camera)
}
