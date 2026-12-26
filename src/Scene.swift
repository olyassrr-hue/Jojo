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
    private let root: SCNNode
    private var limbs: [(leg: Bool, side: Float, bones: [SCNNode])] = []
    private var torsos: [[SCNNode?]] = []
    private var rest: [(SCNNode, simd_quatf)] = []
    var limbCount: Int { limbs.count }

    init(_ root: SCNNode, _ e: Entry) {
        self.root = root
        func find(_ n: String) -> SCNNode? { n.isEmpty ? nil : root.childNode(withName: n, recursively: true) }
        for c in e.chains {
            let b = c.bones.compactMap(find)
            guard b.count == 3 else { continue }
            let x = root.simdConvertPosition(b[0].simdWorldPosition, from: nil).x
            limbs.append((c.leg, x < 0 ? -1 : 1, b))
        }
        torsos = e.torsos.map { $0.map(find) }
        let all = limbs.flatMap { $0.bones } + torsos.flatMap { $0 }.compactMap { $0 }
        rest = all.map { ($0, $0.simdOrientation) }
    }
    private func turn(_ bone: SCNNode, _ q: simd_quatf) {
        let r = root.simdWorldOrientation
        bone.simdWorldOrientation = r * q * r.inverse * bone.simdWorldOrientation
    }
    func apply(_ p: Pose) {
        for (bone, q) in rest { bone.simdOrientation = q }
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0)
        for t in torsos {
            for i in 0..<2 { if let b = t[i] { turn(b, simd_quatf(angle: p.s[1] / 2, axis: y) * simd_quatf(angle: p.s[0] / 2, axis: x)) } }
            if let b = t[3] ?? t[2] { turn(b, simd_quatf(angle: p.s[2], axis: x) * simd_quatf(angle: -p.s[1] * 0.8, axis: y)) }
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
    for x in [-4.2, 4.2] as [Float] { put(root, box(0.3, 0.8, 3), .white, x, 0.4, -0.5).geometry?.firstMaterial?.diffuse.contents = stoneImage }
    for x in [-14, -3, 9] as [Float] {
        put(root, SCNPyramid(width: 9, height: 6, length: 9), far, x, 0, -22)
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
