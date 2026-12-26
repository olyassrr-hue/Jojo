import SwiftUI
import SceneKit

enum Kind { case strike, launch, dash, shot, grab, counter, time }
struct Move {
    let name: String; let kind: Kind; let startup, active, recovery: Int
    let damage, reach: Float; let rank: Int; var every = 0; var cost: Float = 0
}
let jab = Move(name: "Light", kind: .strike, startup: 5, active: 3, recovery: 10, damage: 40, reach: 1.3, rank: 1)
let mid = Move(name: "Medium", kind: .strike, startup: 9, active: 4, recovery: 16, damage: 70, reach: 1.5, rank: 2)
let big = Move(name: "Heavy", kind: .strike, startup: 15, active: 5, recovery: 24, damage: 115, reach: 1.7, rank: 3)

struct Kit { let special, rise, rush, hha, gha: Move; var time: Move? = nil }
func kit(_ n: String) -> Kit {
    func make(_ special: String, _ kind: Kind, _ rise: String, _ rush: String, _ hha: String, _ gha: String, time: String? = nil) -> Kit {
        let reach: Float = kind == .shot ? 7 : kind == .dash ? 3 : 1.4
        return Kit(
            special: Move(name: special, kind: kind, startup: kind == .counter ? 3 : 18, active: kind == .counter ? 30 : 5, recovery: 24, damage: 100, reach: reach, rank: 4),
            rise: Move(name: rise, kind: .launch, startup: 10, active: 6, recovery: 28, damage: 85, reach: 1.5, rank: 4),
            rush: Move(name: rush, kind: .strike, startup: 10, active: 40, recovery: 22, damage: 18, reach: 1.8, rank: 5, every: 5),
            hha: Move(name: hha, kind: .dash, startup: 16, active: 20, recovery: 30, damage: 70, reach: 3, rank: 6, every: 5, cost: 100),
            gha: Move(name: gha, kind: .dash, startup: 24, active: 48, recovery: 40, damage: 65, reach: 6, rank: 7, every: 6, cost: 200),
            time: time.map { Move(name: $0, kind: .time, startup: 6, active: 1, recovery: 8, damage: 0, reach: 20, rank: 6, cost: 100) })
    }
    if n.contains("Diavolo") { return make("Crimson Grab", .grab, "Rising Chop", "Crimson Flurry", "Severing Blow", "Epitaph Finale", time: "Time Erase") }
    if n.contains("Dio") { return make("Knife Throw", .shot, "Rising Kick", "Muda Barrage", "Blood Drain Rush", "Road Roller", time: "Time Stop") }
    if n.contains("Funny") { return make("Flag Counter", .counter, "Gate Uppercut", "D4C Rush", "Dimension Slam", "Love Train") }
    if n.contains("Josuke") { return make("Glass Shot", .shot, "Restoring Upper", "Dora Barrage", "Crazy Impact", "Stone Prison") }
    if n.contains("Avdol") { return make("Crossfire", .shot, "Flame Pillar", "Red Bind Rush", "Fire Ankh", "Crossfire Hurricane") }
    return make("Space Scrape", .dash, "Hand Sweep", "Hando Flurry", "Void Erase", "Total Erasure")
}

struct Fighter {
    var x: Float; var y: Float = 0; var vy: Float = 0
    var hp: Float = 1000; var guardGauge: Float = 100; var meter: Float = 0
    var move: Move? = nil; var frame = 0; var hit = false; var stun = 0; var dodge = 0
    var guarding = false; var walk: Float = 0; var combo = 0; var queued: Float = 0

    mutating func attack(_ m: Move) {
        guard stun == 0, dodge == 0, y == 0, meter >= m.cost else { return }
        var next = m
        if let cur = move {
            if hit, m.rank == 1, cur.rank < 3 { next = cur.rank == 1 ? mid : big }  // Easy Beat
            else if !(hit && m.rank > cur.rank) { return }
        }
        meter -= next.cost; move = next; frame = 0; hit = false
    }
    mutating func flashCancel() {
        if move != nil && meter >= 100 { meter -= 100; move = nil }
    }
    mutating func evade() {
        if dodge == 0 && stun == 0 { dodge = 24; move = nil }
    }
}

final class Match: NSObject, ObservableObject {
    @Published var a = Fighter(x: -1.3)
    @Published var b = Fighter(x: 1.3)
    @Published var clock = 99 * 60
    @Published var wins = [0, 0]
    @Published var banner = "ROUND 1"
    @Published var over = false
    @Published var paused = false
    @Published var stopped = 0
    let kits: [Kit]
    let scene: SCNScene
    private let camera: SCNNode
    private let nodes = [SCNNode(), SCNNode()], shadows = [SCNNode(), SCNNode()], shots = [SCNNode(), SCNNode()]
    private var rigs: [Rig] = []
    private var lean: [Float] = [0, 0]
    private var link: CADisplayLink?
    private var intro = 90, freeze = 0, slow = 0, round = 1, aiWait = 0, ticks = 0, ended = false, stopper = 0

    init(_ p: Entry, _ q: Entry) {
        (scene, camera) = stage()
        kits = [kit(p.name), kit(q.name)]
        super.init()
        for (i, e) in [p, q].enumerated() {
            let model = modelNode(e)
            nodes[i].addChildNode(model)
            scene.rootNode.addChildNode(nodes[i])
            rigs.append(Rig(model, e))
            let disc = put(scene.rootNode, SCNCylinder(radius: 0.55, height: 0.01), .black, 0, 0.01, 0)
            disc.opacity = 0.4; shadows[i].addChildNode(disc)
            scene.rootNode.addChildNode(shadows[i])
            let ball = put(shots[i], SCNSphere(radius: 0.16), i == 0 ? .yellow : .red, 0, 0, 0)
            ball.geometry?.firstMaterial?.lightingModel = .constant
            shots[i].isHidden = true; scene.rootNode.addChildNode(shots[i])
        }
    }
    func start() {
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
    }
    func stop() { link?.invalidate(); link = nil }

    private func step(_ f: inout Fighter, _ o: inout Fighter, _ i: Int, _ dir: Float) {
        if f.dodge > 0 { f.dodge -= 1 }
        if f.y > 0 || f.vy > 0 { f.y = max(0, f.y + f.vy); f.vy -= 0.008; if f.y == 0 { f.vy = 0 } }
        if f.stun > 0 { f.stun -= 1; if f.stun == 0 { o.combo = 0 }; return }
        guard let m = f.move else {
            if !f.guarding && f.dodge == 0 { f.x += f.walk * 0.045 }
            f.guardGauge = min(100, f.guardGauge + 0.15)
            return
        }
        f.frame += 1
        if f.frame == 1 && m.rank >= 6 { banner = m.name.uppercased() + "!"; freeze = m.rank == 7 ? 45 : 20 }
        if m.kind == .dash && f.frame < m.startup + m.active && abs(o.x - f.x) > 1 { f.x += dir * 0.09 }
        let live = f.frame >= m.startup && f.frame < m.startup + m.active
        let again = m.every > 0 && (f.frame - m.startup) % m.every == 0
        if live && m.kind == .time && !f.hit {
            f.hit = true; stopped = 180; stopper = i
            if m.name == "Time Erase" { f.x = o.x + dir * 0.9 }
        } else if live && (!f.hit || again) && m.kind != .counter && m.kind != .time
                    && abs(o.x - f.x) <= m.reach && o.dodge == 0 {
            strike(&f, &o, m, dir)
        }
        if f.frame >= m.startup + m.active + m.recovery { f.move = nil }
    }

    private func strike(_ f: inout Fighter, _ o: inout Fighter, _ m: Move, _ dir: Float) {
        f.hit = true; freeze = m.every > 0 ? 2 : 4 + m.rank
        if m.cost == 0 { f.meter = min(300, f.meter + m.damage / 4) }
        if let c = o.move, c.kind == .counter, o.frame >= c.startup {
            f.hp = max(0, f.hp - 140); f.stun = 40; f.move = nil; banner = "COUNTER!"
            return
        }
        o.x += dir * (m.every > 0 ? 0.03 : 0.1 * Float(min(m.rank, 4)))
        if stopped > 0 { o.queued += m.damage; return }
        if o.guarding && o.move == nil && m.kind != .grab {
            o.guardGauge -= m.damage / 3; o.stun = 8
            if o.guardGauge <= 0 { o.guardGauge = 100; o.stun = 110; banner = "GUARD CRUSH!" }
            return
        }
        f.combo += 1; o.hp = max(0, o.hp - m.damage)
        o.meter = min(300, o.meter + m.damage / 8)
        o.stun = m.every > 0 ? 14 : 14 + m.rank * 4; o.move = nil
        if m.kind == .launch || o.y > 0 { o.vy = m.kind == .launch ? 0.14 : 0.06 }
        banner = f.combo > 1 ? "\(f.combo) HITS!" : m.name
    }

    private func think() {
        let gap = abs(a.x - b.x), k = kits[1]
        b.walk = gap > 1.3 ? -1 : 0
        aiWait -= 1
        guard aiWait <= 0 else { return }
        aiWait = Int.random(in: 14...34)
        b.guarding = a.move != nil && Bool.random()
        if b.guarding { return }
        if b.meter >= 200 && gap < 4 { b.attack(k.gha) }
        else if gap < 1.6 { b.attack([jab, mid, big, k.rise, k.rush].randomElement()!) }
        else if Int.random(in: 0...3) == 0 { b.attack(k.special) }
    }

    func dodge() {
        a.evade()
        if let m = b.move, b.frame < m.startup + m.active, abs(a.x - b.x) <= m.reach { slow = 50; banner = "STYLISH EVADE!" }
    }

    @objc private func tick() {
        if over || paused { return }
        ticks += 1
        if intro > 0 {
            intro -= 1
            if intro == 0 { if ended { nextRound() } else { banner = "FIGHT!" } }
        } else if freeze > 0 {
            freeze -= 1
        } else if !ended {
            if stopped == 0 || stopper == 1 { think() }
            if stopped == 0 || stopper == 0 { step(&a, &b, 0, 1) }
            if (stopped == 0 && (slow == 0 || ticks % 3 == 0)) || (stopped > 0 && stopper == 1) { step(&b, &a, 1, -1) }
            if slow > 0 { slow -= 1 }
            if stopped > 0 {
                stopped -= 1
                if stopped == 0 {
                    for f in [\Match.a, \Match.b] where self[keyPath: f].queued > 0 {
                        self[keyPath: f].hp = max(0, self[keyPath: f].hp - self[keyPath: f].queued)
                        self[keyPath: f].queued = 0; self[keyPath: f].stun = 30
                        banner = "TIME RESUMES!"
                    }
                }
            } else { clock -= 1 }
            a.x = max(-3.5, min(a.x, 2.8)); b.x = min(3.5, max(b.x, a.x + 0.7)); a.x = min(a.x, b.x - 0.7)
            if a.hp <= 0 || b.hp <= 0 || clock <= 0 {
                if a.hp >= b.hp { wins[0] += 1 }
                if b.hp >= a.hp { wins[1] += 1 }
                ended = true; stopped = 0; intro = 180; banner = clock <= 0 ? "TIME!" : "RETIRED!"
            }
        }
        animate(0, a, b, 1); animate(1, b, a, -1)
        direct()
    }

    /// 3/4 low-angle camera that zooms with distance and cuts in on ultimates and K.O.
    private func direct() {
        var focus = (a.x + b.x) / 2, dist = max(4.8, (abs(a.x - b.x) + 2) * 1.2)
        for f in [a, b] where (f.move?.rank ?? 0) >= 6 && freeze > 0 { focus = f.x; dist = 3.6 }
        if ended { dist = 4.4 }
        let yaw: Float = 0.3
        let goal = SIMD3<Float>(focus + sin(yaw) * dist, 0.85, cos(yaw) * dist)
        camera.simdPosition += (goal - camera.simdPosition) * 0.12
        if freeze > 0 { camera.simdPosition.x += Float.random(in: -0.03...0.03) }
        camera.look(at: SCNVector3(camera.simdPosition.x - sin(yaw) * dist, 1.3, 0))
    }

    private func animate(_ i: Int, _ f: Fighter, _ o: Fighter, _ dir: Float) {
        let t = Float(ticks) / 60
        let n = nodes[i]
        var x = f.x, y = f.y + sin(t * 3) * 0.015
        var tilt: Float = f.walk * -dir * 0.1, twist = sin(t * 3) * 0.04
        var out: Float = 0, kick: Float = 0, m = f.move
        if let mv = m {
            if f.frame < mv.startup { twist = -0.5; x -= dir * 0.12; tilt = -0.1 }
            else if f.frame < mv.startup + mv.active {
                out = 1; twist = 0.35; tilt = 0.12 + 0.04 * Float(mv.rank); x += dir * 0.2
                if mv.every > 0 { x += Float.random(in: -0.05...0.05) }
                if mv.kind == .launch { kick = 1 }
            }
        }
        if f.stun > 0 { tilt = -0.3; if f.stun > 40 { twist = sin(t * 14) * 0.35 } }
        let down = f.hp <= 0
        if down { tilt = -1.5; y = 0.15; m = nil }
        lean[i] += (tilt - lean[i]) * (down ? 0.05 : 0.3)
        let won = ended && o.hp <= 0
        n.position = SCNVector3(x, y, f.dodge > 0 ? -0.7 : 0)
        // Open stance: 14 degrees toward the camera. Positive tilt leans into the opponent.
        n.simdOrientation = simd_quatf(angle: dir * 1.33, axis: SIMD3<Float>(0, 1, 0)) * simd_quatf(angle: lean[i], axis: SIMD3<Float>(1, 0, 0))
        shadows[i].position = SCNVector3(x, 0, 0)
        let barrage = (m?.every ?? 0) > 0 && out > 0
        rigs[i].pose(twist: twist, speed: out > 0 ? 0.7 : 0.25) { leg, side in
            if leg {
                let swing = f.walk == 0 ? 0 : sin(t * 11) * 0.45 * side
                let lift: Float = side > 0 ? kick * 1.6 : 0
                return [SIMD3<Float>(side * 0.12, -1 + lift * 0.8, swing + lift)]
            }
            if won { return side > 0 ? [SIMD3<Float>(0.3, 1, 0), SIMD3<Float>(0, 1, 0)] : [SIMD3<Float>(-0.4, -1, 0), SIMD3<Float>(0, -1, 0.3)] }
            if down || f.stun > 0 { return [SIMD3<Float>(side, -0.4, -0.3), SIMD3<Float>(side * 0.5, -0.8, 0)] }
            if f.guarding { return [SIMD3<Float>(side * 0.2, -0.6, 0.8), SIMD3<Float>(-side * 0.5, 1, 0.3)] }
            let punching = barrage ? (Int(t * 15) % 2 == 0) == (side > 0) : side > 0
            if out > 0 && punching { return [SIMD3<Float>(side * 0.15, kick * 0.6, 1), SIMD3<Float>(0, kick, 1)] }
            return [SIMD3<Float>(side * 0.45, -1, 0.1), SIMD3<Float>(-side * 0.1, 0.35 + sin(t * 3) * 0.1, 1)]
        }
        if let mv = f.move, mv.kind == .shot, f.frame >= 8, f.frame < mv.startup {
            let p = Float(f.frame - 8) / Float(mv.startup - 8)
            shots[i].isHidden = false; shots[i].position = SCNVector3(f.x + (o.x - f.x) * p, 1.2, 0)
        } else { shots[i].isHidden = true }
    }

    private func nextRound() {
        if wins.max()! >= 2 {
            over = true; banner = wins[0] == wins[1] ? "DRAW" : wins[0] > wins[1] ? "YOU WIN" : "YOU LOSE"
            return
        }
        round += 1; ended = false; intro = 90; banner = "ROUND \(round)"; clock = 99 * 60
        a = Fighter(x: -1.3, meter: a.meter); b = Fighter(x: 1.3, meter: b.meter)
    }
}
