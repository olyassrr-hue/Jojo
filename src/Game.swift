import SwiftUI
import SceneKit
import simd

enum Kind { case strike, launch, dash, shot, grab, counter, time }
struct Move {
    let name: String; let kind: Kind; let startup, active, recovery: Int
    let damage, reach: Float; let rank: Int; var every = 0; var cost: Float = 0
}
let jab = Move(name: "Light", kind: .strike, startup: 5, active: 3, recovery: 10, damage: 40, reach: 1.3, rank: 1)
let mid = Move(name: "Medium", kind: .strike, startup: 9, active: 4, recovery: 16, damage: 70, reach: 1.5, rank: 2)
let big = Move(name: "Heavy", kind: .strike, startup: 15, active: 5, recovery: 24, damage: 115, reach: 1.7, rank: 3)

struct Kit {
    let light, mid, heavy, special, rise, rush, hha, gha: Move
    var time: Move? = nil
}

/// Per-fighter movesets. Each active fighter gets a distinct L/M/H chain plus
/// launcher, command special, Rush, HHA, GHA and (where applicable) time manipulation.
func kit(_ n: String) -> Kit {
    func make(_ l: String, _ m: String, _ h: String, _ special: String, _ kind: Kind,
              _ rise: String, _ rush: String, _ hha: String, _ gha: String, time: String? = nil) -> Kit {
        let reach: Float = kind == .shot ? 7 : kind == .dash ? 3 : 1.4
        return Kit(
            light: Move(name: l, kind: .strike, startup: 5, active: 3, recovery: 10, damage: 40, reach: 1.3, rank: 1),
            mid: Move(name: m, kind: .strike, startup: 9, active: 4, recovery: 16, damage: 70, reach: 1.5, rank: 2),
            heavy: Move(name: h, kind: .strike, startup: 15, active: 5, recovery: 24, damage: 115, reach: 1.7, rank: 3),
            special: Move(name: special, kind: kind, startup: kind == .counter ? 3 : 18, active: kind == .counter ? 30 : 5, recovery: 24, damage: 100, reach: reach, rank: 4),
            rise: Move(name: rise, kind: .launch, startup: 10, active: 6, recovery: 28, damage: 85, reach: 1.5, rank: 4),
            rush: Move(name: rush, kind: .strike, startup: 10, active: 40, recovery: 22, damage: 18, reach: 1.8, rank: 5, every: 5),
            hha: Move(name: hha, kind: .dash, startup: 16, active: 20, recovery: 30, damage: 70, reach: 3, rank: 6, every: 5, cost: 100),
            gha: Move(name: gha, kind: .dash, startup: 24, active: 48, recovery: 40, damage: 65, reach: 6, rank: 7, every: 6, cost: 200),
            time: time.map { Move(name: $0, kind: .time, startup: 6, active: 1, recovery: 8, damage: 0, reach: 20, rank: 6, cost: 100) }
        )
    }
    if n.contains("Diavolo") {
        return make("Crimson Jab", "Crimson Hook", "Crimson Kick", "Crimson Grab", .grab,
                    "Rising Chop", "Crimson Flurry", "Severing Blow", "Epitaph Finale", time: "Time Erase")
    }
    if n.contains("Dio") {
        return make("Muda Jab", "Knife Hand", "Muda Kick", "Knife Throw", .shot,
                    "Rising Kick", "Muda Barrage", "Blood Drain Rush", "Road Roller", time: "Time Stop")
    }
    if n.contains("Valentine") {
        return make("Flag Jab", "Flag Sweep", "Flag Crash", "Flag Counter", .counter,
                    "Gate Uppercut", "D4C Rush", "Dimension Slam", "Love Train")
    }
    if n.contains("Josuke") {
        return make("Crazy Jab", "Restore Hook", "Dora Kick", "Glass Shot", .shot,
                    "Restoring Upper", "Dora Barrage", "Crazy Impact", "Stone Prison")
    }
    if n.contains("Avdol") {
        return make("Flame Jab", "Cross Hook", "Red Kick", "Crossfire", .shot,
                    "Flame Pillar", "Red Bind Rush", "Fire Ankh", "Crossfire Hurricane")
    }
    return make("Hand Jab", "Space Sweep", "Void Kick", "Space Scrape", .dash,
                "Hand Sweep", "Hando Flurry", "Void Erase", "Total Erasure")
}

struct Fighter {
    var x: Float; var y: Float = 0; var vy: Float = 0
    var hp: Float = 1000; var guardGauge: Float = 100; var meter: Float = 0
    var move: Move? = nil; var frame = 0; var hit = false; var stun = 0; var dodge = 0
    var guarding = false; var walk: Float = 0; var combo = 0; var queued: Float = 0
    var dash = 0
    var pending: Move? = nil

    mutating func attack(_ m: Move, _ k: Kit? = nil) {
        guard stun == 0, dodge == 0, y == 0, meter >= m.cost else { return }
        var next = m
        if let cur = move {
            if m.rank == 1, let k = k {
                // Easy Beat: tap L on hit to auto-chain L -> M -> H.
                if cur.rank >= 3 { return }
                if !hit { pending = cur.rank == 1 ? k.mid : k.heavy; return }
                next = cur.rank == 1 ? k.mid : k.heavy
            } else if hit && m.rank > cur.rank {
                next = m
            } else { return }
        }
        meter -= next.cost; move = next; frame = 0; hit = false; pending = nil
    }
    @discardableResult
    mutating func flashCancel() -> Bool {
        if move != nil && meter >= 100 { meter -= 100; move = nil; pending = nil; frame = 0; return true }
        return false
    }
    mutating func evade() {
        if dodge == 0 && stun == 0 { dodge = 24; move = nil; pending = nil }
    }
    mutating func dashMove() {
        if dash == 0 && stun == 0 && dodge == 0 && y == 0 && move == nil { dash = 12 }
    }
}

enum DummyMode: String, CaseIterable, Identifiable {
    case stand = "Stand", block = "Block", cpu = "CPU"
    var id: String { rawValue }
}
enum PauseTab: String { case moves = "Moves", training = "Training" }
enum CalloutStyle: Equatable { case normal, special, superK, evade, system }
struct Callout: Identifiable, Equatable {
    let id: UUID
    let text: String
    var ttl: Int
    let style: CalloutStyle
    init(text: String, ttl: Int, style: CalloutStyle) {
        self.id = UUID(); self.text = text; self.ttl = ttl; self.style = style
    }
}
struct TimeFX {
    let title: String
    let tint: Color
    var frames: Int
}

func shortName(_ n: String) -> String {
    if n.contains("Diavolo") { return "DIAVOLO" }
    if n.contains("Valentine") { return "VALENTINE" }
    if n.contains("Rigged Dio") { return "RIGGED DIO" }
    if n.contains("Dio") { return "DIO" }
    if n.contains("Josuke") { return "JOSUKE" }
    if n.contains("Avdol") { return "AVDOL" }
    if n.contains("Okuyasu") { return "OKUYASU" }
    return n.uppercased()
}

final class Match: NSObject, ObservableObject {
    @Published var a = Fighter(x: -1.3)
    @Published var b = Fighter(x: 1.3)
    @Published var clock = 99 * 60
    @Published var wins = [0, 0]
    @Published var round = 1
    @Published var over = false
    @Published var paused = false
    @Published var stopped = 0
    @Published var trail: [Float] = [1000, 1000]
    @Published var callouts: [Callout] = []
    @Published var timeFX: TimeFX? = nil
    @Published var training = false
    @Published var pauseTab: PauseTab = .moves
    @Published var dummy: DummyMode = .stand
    @Published var infHP = false
    @Published var infMeter = false
    @Published var trainFrame = 0
    @Published var trainCombo = 0
    @Published var trainDamage = 0

    private var shown: [Pose] = [stance, stance]
    let kits: [Kit]
    let names: [String]
    let scene: SCNScene
    let limbCounts: [Int]
    var limbCount: Int { limbCounts.first ?? 0 }

    private let cameraNode: SCNNode
    private let nodes: [SCNNode]
    private let shadows: [SCNNode]
    private let shots: [SCNNode]
    private let rigs: [Rig]
    private let cam = CameraRig()
    private var lean: [Float] = [0, 0]
    private var comboDmg: [Int] = [0, 0]
    private var link: CADisplayLink?
    private var intro = 90, freeze = 0, slow = 0, aiWait = 0, ticks = 0, ended = false, stopper = 0

    init(_ p: Entry, _ q: Entry) {
        let st = stage()
        scene = st.0
        cameraNode = st.1
        kits = [kit(p.name), kit(q.name)]
        names = [shortName(p.name), shortName(q.name)]
        var ns: [SCNNode] = [], sh: [SCNNode] = [], sp: [SCNNode] = [], rs: [Rig] = []
        for (i, e) in [p, q].enumerated() {
            let holder = SCNNode()
            let model = modelNode(e)
            holder.addChildNode(model)
            st.0.rootNode.addChildNode(holder)
            ns.append(holder)
            rs.append(Rig(model, e))
            let shadow = SCNNode()
            shadow.addChildNode(contactShadow())
            st.0.rootNode.addChildNode(shadow)
            sh.append(shadow)
            let shot = SCNNode()
            let ball = put(shot, SCNSphere(radius: 0.16), i == 0 ? .yellow : .red, 0, 0, 0)
            ball.geometry?.firstMaterial?.lightingModel = .constant
            shot.isHidden = true
            st.0.rootNode.addChildNode(shot)
            sp.append(shot)
        }
        nodes = ns; shadows = sh; shots = sp; rigs = rs
        limbCounts = rs.map { $0.limbCount }
        super.init()
        cam.attach(camera: st.1)
    }

    func start() {
        guard link == nil else { return }
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
    }
    func stop() { link?.invalidate(); link = nil }

    // MARK: - Callouts

    func say(_ text: String, _ style: CalloutStyle = .normal, ttl: Int = 42) {
        if let idx = callouts.lastIndex(where: { $0.text == text }) {
            callouts[idx].ttl = max(callouts[idx].ttl, ttl)
            return
        }
        if style == .normal || style == .evade {
            // Keep the queue short: drop the oldest low-priority callout when full.
            let low = callouts.filter { $0.style == .normal || $0.style == .evade }
            if callouts.count >= 4, let first = low.first, let i = callouts.firstIndex(where: { $0.id == first.id }) {
                callouts.remove(at: i)
            }
        } else {
            callouts.removeAll { $0.style == .normal }
        }
        callouts.append(Callout(text: text, ttl: ttl, style: style))
        if callouts.count > 4 { callouts.removeFirst(callouts.count - 4) }
    }

    // MARK: - Player actions

    func playerAttack(_ m: Move) { a.attack(m, kits[0]) }
    func flashCancel() {
        if a.flashCancel() { say("FLASH CANCEL!", .special, ttl: 24) }
    }
    func dash() { a.dashMove() }
    func dodge() {
        a.evade()
        if let m = b.move, b.frame < m.startup + m.active, abs(a.x - b.x) <= m.reach {
            slow = 50
            say("STYLISH EVADE!", .evade, ttl: 40)
        }
    }
    func resetPositions() {
        a = Fighter(x: -1.3, meter: a.meter)
        b = Fighter(x: 1.3, meter: b.meter)
        trail = [1000, 1000]
        trainCombo = 0; trainDamage = 0; trainFrame = 0
        stopped = 0; stopper = 0; freeze = 0; slow = 0; timeFX = nil
        comboDmg = [0, 0]
        callouts.removeAll()
    }

    // MARK: - Simulation

    private func step(_ f: inout Fighter, _ o: inout Fighter, _ i: Int, _ dir: Float) {
        if f.dodge > 0 { f.dodge -= 1 }
        if f.y > 0 || f.vy > 0 { f.y = max(0, f.y + f.vy); f.vy -= 0.008; if f.y == 0 { f.vy = 0 } }
        if f.dash > 0 {
            f.dash -= 1
            f.x += dir * 0.11
            emitAfterimage(i, f, dir)
        }
        if f.stun > 0 {
            f.stun -= 1
            if f.stun == 0 {
                o.combo = 0
                comboDmg[1 - i] = 0
                if i == 1 { trainCombo = 0; trainDamage = 0 }
            }
            return
        }
        if f.move == nil, let p = f.pending {
            f.pending = nil
            if f.dodge == 0 && f.y == 0 && f.meter >= p.cost {
                f.meter -= p.cost; f.move = p; f.frame = 0; f.hit = false
            }
        }
        guard let m = f.move else {
            if !f.guarding && f.dodge == 0 { f.x += f.walk * 0.045 }
            f.guardGauge = min(100, f.guardGauge + 0.15)
            return
        }
        f.frame += 1
        if i == 0 { trainFrame = f.frame }
        if f.frame == 1 {
            if m.rank >= 6 {
                say(m.name.uppercased() + "!", .superK, ttl: 70)
                freeze = m.rank == 7 ? 45 : 20
            } else if m.rank == 5 {
                say(m.name.uppercased() + "!", .special, ttl: 34)
            } else if m.rank == 4 {
                say(m.name.uppercased(), .normal, ttl: 26)
            }
        }
        if m.kind == .dash && f.frame < m.startup + m.active && abs(o.x - f.x) > 1 {
            f.x += dir * 0.09
            emitAfterimage(i, f, dir)
        }
        let live = f.frame >= m.startup && f.frame < m.startup + m.active
        let again = m.every > 0 && (f.frame - m.startup) % m.every == 0
        if live && m.kind == .time && !f.hit {
            f.hit = true
            stopped = 180; stopper = i
            timeFX = TimeFX(title: m.name.uppercased(), tint: i == 0 ? Color.purple : Color(red: 0.85, green: 0.08, blue: 0.2), frames: 180)
            say(m.name.uppercased() + "!", .superK, ttl: 100)
            spawnSlash(in: scene, at: SCNVector3(f.x + dir * 0.5, 1.2, 0.4), dir: dir, color: i == 0 ? UIColor.yellow : UIColor.red, big: true)
            if m.name == "Time Erase" {
                // Diavolo erases the gap and stands right in front of the opponent.
                f.x = o.x - dir * 1.0
                emitAfterimage(i, f, dir)
            }
        } else if live && (!f.hit || again) && m.kind != .counter && m.kind != .time
                    && abs(o.x - f.x) <= m.reach && o.dodge == 0 {
            strike(&f, &o, m, dir, i)
        }
        if f.frame >= m.startup + m.active + m.recovery { f.move = nil }
    }

    private func strike(_ f: inout Fighter, _ o: inout Fighter, _ m: Move, _ dir: Float, _ i: Int) {
        f.hit = true
        freeze = m.every > 0 ? 2 : 4 + m.rank
        cam.kick(dir: dir, power: m.rank >= 5 ? 0.09 : 0.035 + Float(m.rank) * 0.008)
        if m.cost == 0 { f.meter = min(300, f.meter + m.damage / 4) }
        spawnSlash(in: scene, at: SCNVector3(o.x - dir * 0.2, 1.15 + o.y + Float.random(in: -0.08...0.18), 0.35),
                   dir: dir, color: i == 0 ? UIColor.yellow : UIColor.red, big: m.rank >= 4)
        if let c = o.move, c.kind == .counter, o.frame >= c.startup {
            f.hp = max(0, f.hp - 140); f.stun = 40; f.move = nil
            if training && infHP { f.hp = 1000 }
            say("COUNTER!", .superK, ttl: 46)
            hitSpark(o: o, dir: dir)
            cam.kick(dir: -dir, power: 0.12)
            return
        }
        o.x += dir * (m.every > 0 ? 0.03 : 0.1 * Float(min(m.rank, 4)))
        if stopped > 0 {
            o.queued += m.damage
            return
        }
        if o.guarding && o.move == nil && m.kind != .grab {
            o.guardGauge -= m.damage / 3
            o.stun = 8
            if o.guardGauge <= 0 {
                o.guardGauge = 100; o.stun = 110
                say("GUARD CRUSH!", .superK, ttl: 50)
            } else if m.rank >= 3 {
                say("GUARD!", .evade, ttl: 20)
            }
            cam.kick(dir: -dir, power: 0.02)
            return
        }
        hitSpark(o: o, dir: dir)
        f.combo += 1
        let anti = m.kind == .launch && o.y > 0.05
        let dmg = anti ? m.damage * 1.25 : m.damage
        comboDmg[i] += Int(dmg)
        o.hp = max(0, o.hp - dmg)
        o.meter = min(300, o.meter + m.damage / 8)
        o.stun = anti ? 34 : (m.every > 0 ? 14 : 14 + m.rank * 4)
        o.move = nil; o.pending = nil
        if m.kind == .launch || o.y > 0 { o.vy = m.kind == .launch ? (anti ? 0.17 : 0.14) : 0.06 }
        if i == 0 { trainCombo = f.combo; trainDamage = comboDmg[0] }
        if training && infHP { o.hp = 1000; f.hp = 1000 }
    }

    private func hitSpark(o: Fighter, dir: Float) {
        let spark = embers(.yellow, 900)
        spark.loops = false
        spark.emissionDuration = 0.05
        spark.particleLifeSpan = 0.25
        spark.particleSize = 0.07
        spark.emitterShape = nil
        spark.particleVelocity = 4
        spark.spreadingAngle = 180
        sceneTx { scene.addParticleSystem(spark, transform: SCNMatrix4MakeTranslation(o.x - dir * 0.2, 1.3 + o.y, 0.3)) }
    }

    private func emitAfterimage(_ i: Int, _ f: Fighter, _ dir: Float) {
        if ticks % 2 != 0 { return }
        let color = i == 0 ? UIColor(red: 0.4, green: 0.85, blue: 1, alpha: 1) : UIColor(red: 1, green: 0.45, blue: 0.4, alpha: 1)
        spawnAfterimage(in: scene, x: f.x + dir * 0.1, y: f.y, dir: dir, color: color, height: 2.0)
    }

    private func think() {
        if training {
            switch dummy {
            case .stand:
                b.walk = 0; b.guarding = false; return
            case .block:
                b.walk = 0
                b.guarding = a.move != nil && a.move?.kind != .grab && a.move?.kind != .time
                return
            case .cpu:
                break
            }
        }
        let gap = abs(a.x - b.x), k = kits[1]
        b.walk = gap > 1.3 ? -1 : 0
        aiWait -= 1
        guard aiWait <= 0 else { return }
        aiWait = Int.random(in: 14...34)
        b.guarding = a.move != nil && Bool.random()
        if b.guarding { return }
        if b.meter >= 200 && gap < 4 { b.attack(k.gha, k) }
        else if gap < 1.6 { if let m = [k.light, k.mid, k.heavy, k.rise, k.rush].randomElement() { b.attack(m, k) } }
        else if Int.random(in: 0...3) == 0 { b.attack(k.special, k) }
    }

    @objc private func tick() {
        if over || paused { return }
        ticks += 1
        if intro > 0 {
            intro -= 1
            if intro == 0 {
                if ended { nextRound() } else { say("FIGHT!", .superK, ttl: 60) }
            }
        } else if freeze > 0 {
            freeze -= 1
        } else if !ended {
            if training {
                if infMeter { a.meter = 300; b.meter = 300 }
                if infHP { a.hp = 1000; b.hp = 1000 }
            }
            if stopped == 0 || stopper == 1 { think() }
            if stopped == 0 || stopper == 0 { step(&a, &b, 0, 1) }
            if (stopped == 0 && (slow == 0 || ticks % 3 == 0)) || (stopped > 0 && stopper == 1) { step(&b, &a, 1, -1) }
            if slow > 0 { slow -= 1 }
            if stopped > 0 {
                stopped -= 1
                if var fx = timeFX {
                    fx.frames = stopped
                    timeFX = fx
                }
                if stopped == 0 {
                    timeFX = nil
                    for key in [\Match.a, \Match.b] where self[keyPath: key].queued > 0 {
                        self[keyPath: key].hp = max(0, self[keyPath: key].hp - self[keyPath: key].queued)
                        self[keyPath: key].queued = 0; self[keyPath: key].stun = 30
                        say("TIME RESUMES!", .superK, ttl: 40)
                    }
                }
            } else if training {
                clock = 99 * 60
            } else {
                clock -= 1
            }
            separate()
            if training {
                if a.hp <= 0 || b.hp <= 0 {
                    a.hp = 1000; b.hp = 1000; a.stun = 0; b.stun = 0; a.move = nil; b.move = nil
                }
            } else if a.hp <= 0 || b.hp <= 0 || clock <= 0 {
                if a.hp >= b.hp { wins[0] += 1 }
                if b.hp >= a.hp { wins[1] += 1 }
                ended = true; stopped = 0; stopper = 0; timeFX = nil; intro = 180
                say(clock <= 0 ? "TIME!" : "K.O.!", .superK, ttl: 150)
            }
        }
        if !callouts.isEmpty {
            var arr = callouts
            for i in arr.indices { arr[i].ttl -= 1 }
            arr.removeAll { $0.ttl <= 0 }
            if arr != callouts { callouts = arr }
        }
        for (i, hp) in [a.hp, b.hp].enumerated() where trail[i] != hp { trail[i] = max(hp, trail[i] - 4) }
        animate(0, a, b, 1); animate(1, b, a, -1)
        direct()
    }

    /// Fighter-vs-fighter pushback and stage walls. Keeps clear silhouette separation.
    private func separate() {
        a.x = max(stageMinX, min(a.x, stageMaxX - minGap))
        b.x = min(stageMaxX, max(b.x, stageMinX + minGap))
        if b.x - a.x < minGap {
            let center = (a.x + b.x) / 2
            a.x = max(stageMinX, center - minGap / 2)
            b.x = min(stageMaxX, a.x + minGap)
            if b.x - a.x < minGap { a.x = max(stageMinX, b.x - minGap) }
        }
        if a.x < stageMinX { a.x = stageMinX }
        if b.x > stageMaxX { b.x = stageMaxX }
    }

    private func nextRound() {
        if wins.max() ?? 0 >= 2 {
            over = true
            say(wins[0] == wins[1] ? "DRAW" : wins[0] > wins[1] ? "YOU WIN" : "YOU LOSE", .superK, ttl: 600)
            return
        }
        round += 1; ended = false; intro = 90; clock = 99 * 60
        a = Fighter(x: -1.3, meter: a.meter); b = Fighter(x: 1.3, meter: b.meter)
        trail = [1000, 1000]; comboDmg = [0, 0]
        say("ROUND \(round)", .superK, ttl: 70)
    }

    private func direct() {
        cam.update(a: a, b: b, freeze: freeze, ended: ended, tick: ticks)
    }

    private func animate(_ i: Int, _ f: Fighter, _ o: Fighter, _ dir: Float) {
        let t = Float(ticks) / 60
        var goal = stance, speed: Float = 0.25
        goal.d[1].y += sin(t * 4) * 0.12; goal.d[3].y += sin(t * 4 + 1) * 0.12
        goal.s[0] += sin(t * 2.5) * 0.04; goal.s[3] += sin(t * 2.5) * 0.02
        if f.dash > 0 && f.move == nil { goal = dashPose; speed = 0.7 }
        if f.walk != 0 && f.move == nil {
            let w = sin(t * 12) * 0.7
            goal.d[4] = v(0.1, -1, w); goal.d[5] = v(0.1, -1, w - 0.5)
            goal.d[6] = v(0.1, -1, -w); goal.d[7] = v(0.1, -1, -w - 0.5)
            goal.d[0].z -= w * 0.5; goal.d[2].z += w * 0.5; goal.s[0] += f.walk * dir * 0.2
        }
        if f.guarding && f.move == nil { goal = block }
        if f.dodge > 0 { goal = evadePose; speed = 0.7 }
        if let m = f.move {
            let strikePose: Pose = m.kind == .launch ? uppercut : m.every > 0 ? ((f.frame / 4) % 2 == 0 ? jabPose : cross)
                : m.rank == 1 ? jabPose : m.rank == 3 ? kickPose : cross
            speed = 0.55
            if f.frame < m.startup { goal = windup }
            else if f.frame < m.startup + m.active + 5 { goal = strikePose; speed = 0.8 }
            else { goal = strikePose.mix(stance, Float(f.frame - m.startup - m.active) / Float(max(1, m.recovery))) }
        }
        if f.stun > 0 {
            goal = hurt
            if f.stun > 40 {
                // Dizzy sway after a Guard Crush.
                goal.s[0] = sin(t * 3) * 0.14
                goal.s[1] = sin(t * 7) * 0.45
                goal.s[2] = sin(t * 5) * 0.35
                speed = 0.3
            }
        }
        if ended && o.hp <= 0 { goal = victory }
        let down = f.hp <= 0
        if down || f.y > 0 { goal = hurt; speed = 0.12 }
        shown[i] = shown[i].mix(goal, speed)
        let p = shown[i]
        lean[i] += ((down ? -1.5 : f.y > 0 ? -0.8 : f.walk * dir * 0.08) - lean[i]) * (down ? 0.05 : 0.2)
        let x = f.x + dir * p.s[4]
        let n = nodes[i]
        sceneTx {
            n.position = SCNVector3(x, down ? 0.15 : f.y - p.s[3], f.dodge > 0 ? -0.7 : 0)
            n.simdOrientation = simd_quatf(angle: dir * 1.33, axis: SIMD3<Float>(0, 1, 0)) * simd_quatf(angle: lean[i], axis: SIMD3<Float>(1, 0, 0))
        }
        rigs[i].apply(p, time: t)
        rigs[i].updateStandOffset(attacking: f.move != nil && f.frame < (f.move?.startup ?? 0) + (f.move?.active ?? 0) + 6, rush: f.move?.rank == 5, time: t)
        sceneTx {
            if rigs[i].limbCount == 0 {
                // Whole-model fallback for unrigged fighters (Josuke, Avdol).
                n.simdOrientation = n.simdOrientation * simd_quatf(angle: p.s[0], axis: SIMD3<Float>(1, 0, 0)) * simd_quatf(angle: p.s[1], axis: SIMD3<Float>(0, 1, 0))
            }
            shadows[i].position = SCNVector3(f.x, 0, 0)
            let sc = max(0.4, 1 - f.y * 0.5)
            shadows[i].simdScale = SIMD3<Float>(sc, 1, sc)
            if let m = f.move, m.kind == .shot, f.frame >= 8, f.frame < m.startup {
                let k = Float(f.frame - 8) / Float(max(1, m.startup - 8))
                shots[i].isHidden = false
                shots[i].position = SCNVector3(f.x + (o.x - f.x) * k, 1.2, 0)
            } else {
                shots[i].isHidden = true
            }
        }
    }
}

func v(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { SIMD3<Float>(x, y, z) }
let legs = [v(0.2, -1, 0.35), v(0.1, -1, 0), v(0.25, -1, -0.3), v(0.1, -1, -0.45)]
let stance = Pose(d: [v(0.4, -0.8, 0.4), v(-0.2, 0.7, 0.8), v(0.5, -1, 0), v(-0.4, 0.8, 0.6)] + legs, s: [0.1, 0, 0, 0.05, 0])
let windup = Pose(d: [v(0.4, -0.4, 0.7), v(-0.2, 0.6, 0.8), v(0.6, -0.3, -0.9), v(0, 0.2, 1)] + legs, s: [-0.1, -0.6, 0, 0.14, -0.12])
let jabPose = Pose(d: [v(0.05, 0.05, 1), v(-0.05, 0.05, 1), v(0.5, -0.8, -0.2), v(-0.4, 0.8, 0.6)] + legs, s: [0.25, -0.35, 0, 0.08, 0.3])
let cross = Pose(d: [v(0.5, -0.7, -0.5), v(-0.3, 0.8, 0.5), v(-0.05, 0.05, 1), v(-0.1, 0, 1), v(0.2, -0.8, 0.8), v(0.1, -1, 0), v(0.25, -0.8, -0.8), v(0.1, -0.8, -0.8)], s: [0.4, 0.65, -0.2, 0.2, 0.45])
let kickPose = Pose(d: [v(0.8, -0.4, -0.3), v(0.3, 0.7, 0.3), v(0.8, -0.6, -0.5), v(0.2, 0.5, 0.5), v(0.1, 0.1, 1), v(0.05, 0.05, 1), v(0.15, -1, -0.1), v(0.1, -1, -0.1)], s: [-0.4, 0.3, 0.3, 0, 0.35])
let uppercut = Pose(d: [v(0.4, -0.9, 0), v(0, 0.3, 1), v(0.1, 0.7, 0.7), v(-0.1, 1, 0.2)] + legs, s: [-0.3, 0.5, -0.3, -0.12, 0.3])
let block = Pose(d: [v(0.1, -0.1, 1), v(-0.8, 0.8, 0.1), v(0.1, -0.2, 1), v(-0.8, 0.9, 0.1)] + legs, s: [0.25, 0, 0.35, 0.18, -0.1])
let hurt = Pose(d: [v(0.9, -0.3, -0.5), v(0.5, -0.5, -0.3), v(0.9, -0.5, -0.6), v(0.4, -0.8, 0), v(0.2, -1, 0.5), v(0.1, -1, -0.3), v(0.3, -1, -0.3), v(0.1, -1, -0.5)], s: [-0.6, 0.3, -0.6, 0.12, -0.25])
let victory = Pose(d: [v(0.3, 1, 0.1), v(-0.1, 1, 0), v(0.8, -0.8, 0), v(-1, -0.2, 0.4)] + legs, s: [-0.15, -0.3, -0.2, 0, 0])
let dashPose = Pose(d: [v(0.5, -0.5, -0.5), v(0, 0.3, 0.9), v(0.5, -0.5, -0.5), v(0, 0.3, 0.9), v(0.2, -0.9, 0.9), v(0.1, -1, 0.2), v(0.25, -0.9, -0.9), v(0.1, -0.8, -0.6)], s: [0.5, 0, 0, 0.16, -0.2])
let evadePose = Pose(d: [v(0.6, -0.6, 0.3), v(0.2, 0.4, 0.6), v(0.6, -0.6, -0.3), v(0.1, 0.3, 0.7), v(0.3, -1, 0.6), v(0.1, -1, -0.2), v(0.35, -1, -0.5), v(0.1, -1, -0.3)], s: [0.45, -0.35, -0.25, 0.3, -0.2])
