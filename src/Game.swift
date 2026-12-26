import SwiftUI
import SceneKit
import GLTFKit2

struct Entry: Codable { let name, path: String; let minY, height, cx, cz, yaw: Float }
let roster: [Entry] = {
    guard let u = Bundle.main.url(forResource: "roster", withExtension: "json", subdirectory: "GameModels"),
          let d = try? Data(contentsOf: u) else { return [] }
    return (try? JSONDecoder().decode([Entry].self, from: d)) ?? []
}()

/// Loads a model, scaled to 2 units tall with feet on y = 0.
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
    holder.eulerAngles.y = e.yaw
    return holder
}

func stage() -> (SCNScene, SCNNode) {
    let scene = SCNScene()
    scene.background.contents = UIColor(red: 0.12, green: 0.05, blue: 0.2, alpha: 1)
    func light(_ type: SCNLight.LightType, _ color: UIColor, _ power: CGFloat, _ angle: SCNVector3) {
        let n = SCNNode(); n.light = SCNLight()
        n.light?.type = type; n.light?.color = color; n.light?.intensity = power; n.eulerAngles = angle
        scene.rootNode.addChildNode(n)
    }
    light(.ambient, .white, 450, SCNVector3Zero)
    light(.directional, UIColor(red: 1, green: 0.9, blue: 0.75, alpha: 1), 900, SCNVector3(-0.7, 0.5, 0))
    light(.directional, .cyan, 500, SCNVector3(-0.3, 2.6, 0))
    let camera = SCNNode(); camera.camera = SCNCamera()
    camera.camera?.projectionDirection = .horizontal
    camera.camera?.fieldOfView = 45
    camera.position = SCNVector3(0, 1.3, 7)
    scene.rootNode.addChildNode(camera)
    return (scene, camera)
}

struct Move { let startup, active, recovery: Int; let damage, reach: Float; let rank: Int }
let light = Move(startup: 5, active: 3, recovery: 10, damage: 45, reach: 1.3, rank: 1)
let medium = Move(startup: 9, active: 4, recovery: 16, damage: 80, reach: 1.5, rank: 2)
let heavy = Move(startup: 15, active: 5, recovery: 24, damage: 130, reach: 1.7, rank: 3)
let hha = Move(startup: 20, active: 12, recovery: 30, damage: 280, reach: 2.6, rank: 4)

struct Fighter {
    var x: Float; var hp: Float = 1000; var guardGauge: Float = 100; var meter: Float = 0
    var move: Move? = nil; var frame = 0; var hit = false; var stun = 0; var dodge = 0
    var guarding = false; var walk: Float = 0; var combo = 0

    mutating func attack(_ m: Move) {
        guard stun == 0, dodge == 0 else { return }
        if let cur = move, !(hit && m.rank > cur.rank) { return }
        if m.rank == 4 { guard meter >= 100 else { return }; meter -= 100 }
        move = m; frame = 0; hit = false
    }
}

final class Match: NSObject, ObservableObject {
    @Published var a = Fighter(x: -1.5)
    @Published var b = Fighter(x: 1.5)
    @Published var clock = 99 * 60
    @Published var wins = [0, 0]
    @Published var banner = "ROUND 1"
    @Published var over = false
    let scene: SCNScene
    private let camera, nodeA, nodeB: SCNNode
    private var link: CADisplayLink?
    private var intro = 90, freeze = 0, round = 1, aiWait = 0, ended = false

    init(_ p: Entry, _ q: Entry) {
        (scene, camera) = stage()
        nodeA = SCNNode(); nodeB = SCNNode()
        super.init()
        nodeA.addChildNode(modelNode(p)); nodeB.addChildNode(modelNode(q))
        let floor = SCNNode(geometry: SCNBox(width: 12, height: 0.1, length: 3, chamferRadius: 0))
        floor.geometry?.firstMaterial?.diffuse.contents = UIColor.darkGray
        floor.position.y = -0.05
        [floor, nodeA, nodeB].forEach { scene.rootNode.addChildNode($0) }
    }
    func start() {
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
    }
    func stop() { link?.invalidate(); link = nil }

    private func step(_ f: inout Fighter, _ o: inout Fighter, _ dir: Float) {
        if f.dodge > 0 { f.dodge -= 1 }
        if f.stun > 0 { f.stun -= 1; if f.stun == 0 { o.combo = 0 }; return }
        if let m = f.move {
            f.frame += 1
            if !f.hit, f.frame >= m.startup, f.frame < m.startup + m.active,
               abs(o.x - f.x) <= m.reach, o.dodge == 0 {
                f.hit = true; freeze = 4 + m.rank * 2
                f.meter = min(300, f.meter + m.damage / 5)
                o.x = max(-4, min(4, o.x + dir * 0.12 * Float(m.rank)))
                if o.guarding && o.move == nil && o.stun == 0 {
                    o.guardGauge -= m.damage / 4; o.stun = 8; f.combo = 0
                    if o.guardGauge <= 0 { o.guardGauge = 100; o.stun = 100; banner = "GUARD CRUSH!"; intro = 0 }
                } else {
                    f.combo += 1; o.hp = max(0, o.hp - m.damage)
                    o.meter = min(300, o.meter + m.damage / 8)
                    o.stun = 14 + m.rank * 5; o.move = nil
                    banner = m.rank == 4 ? "HHA!" : f.combo > 1 ? "\(f.combo) HITS!" : ""
                }
            }
            if f.frame >= m.startup + m.active + m.recovery { f.move = nil }
        } else {
            if !f.guarding && f.dodge == 0 { f.x += f.walk * 0.045 }
            f.guardGauge = min(100, f.guardGauge + 0.15)
        }
    }

    private func think() {
        let gap = abs(a.x - b.x)
        b.walk = gap > 1.3 ? -1 : 0
        aiWait -= 1
        guard aiWait <= 0 else { return }
        aiWait = Int.random(in: 14...36)
        b.guarding = a.move != nil && Bool.random()
        if !b.guarding && gap < 1.6 { b.attack(b.meter >= 100 ? hha : [light, medium, heavy].randomElement()!) }
    }

    @objc private func tick() {
        if over { return }
        if intro > 0 {
            intro -= 1
            if intro == 0 {
                if ended { nextRound() } else { banner = "FIGHT!" }
            }
        } else if freeze > 0 {
            freeze -= 1
        } else if !ended {
            think()
            step(&a, &b, 1); step(&b, &a, -1)
            a.x = max(-4, min(a.x, b.x - 0.7)); b.x = min(4, max(b.x, a.x + 0.7))
            clock -= 1
            if a.hp <= 0 || b.hp <= 0 || clock <= 0 {
                if a.hp >= b.hp { wins[0] += 1 }
                if b.hp >= a.hp { wins[1] += 1 }
                ended = true; intro = 150; banner = clock <= 0 ? "TIME!" : "RETIRED!"
            }
        }
        pose(nodeA, a, 1); pose(nodeB, b, -1)
        let gap = abs(a.x - b.x)
        camera.position = SCNVector3((a.x + b.x) / 2, 1.3, 4.5 + gap * 1.1)
        if freeze > 0 { camera.position.x += Float.random(in: -0.04...0.04) }
    }

    private func nextRound() {
        if wins.max()! >= 2 {
            over = true; banner = wins[0] == wins[1] ? "DRAW" : wins[0] > wins[1] ? "YOU WIN" : "YOU LOSE"
            return
        }
        round += 1; ended = false; intro = 90; banner = "ROUND \(round)"; clock = 99 * 60
        a = Fighter(x: -1.5, meter: a.meter); b = Fighter(x: 1.5, meter: b.meter)
    }

    /// Whole-model motion; limbs are not posed yet.
    private func pose(_ n: SCNNode, _ f: Fighter, _ dir: Float) {
        var x = f.x, lean: Float = f.walk * -0.08, y: Float = sin(Float(clock) / 14) * 0.02
        if let m = f.move {
            if f.frame < m.startup { x -= dir * 0.15; lean = dir * 0.12 }
            else if f.frame < m.startup + m.active {
                x += dir * (0.2 + 0.1 * Float(m.rank)); lean = -dir * 0.1 * Float(m.rank)
                if m.rank == 4 { x += Float.random(in: -0.15...0.15) }
            }
        }
        if f.stun > 0 { lean = dir * 0.25 }
        if f.hp <= 0 { lean = dir * 1.45; y = 0.15 }
        n.position = SCNVector3(x, y, f.dodge > 0 ? -0.8 : 0)
        n.eulerAngles = SCNVector3(0, dir * .pi / 2 * 0.8, 0)
        n.simdOrientation = simd_quatf(angle: lean, axis: SIMD3<Float>(0, 0, 1)) * n.simdOrientation
        n.scale.y = f.guarding ? 0.93 : 1
    }
}
