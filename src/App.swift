import SwiftUI
import SceneKit

@main struct JoJoApp: App {
    var body: some Scene { WindowGroup { Root().preferredColorScheme(.dark) } }
}

struct Root: View {
    @State private var match: Match?
    var body: some View {
        if let m = match { FightView(match: m) { match = nil } }
        else { SelectView { match = Match($0, $1) } }
    }
}

struct Slant: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(12, r.height * 0.5)
        var p = Path()
        p.addLines([CGPoint(x: r.minX + k, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX - k, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)])
        p.closeSubpath()
        return p
    }
}
let gold = LinearGradient(colors: [.yellow, .orange], startPoint: .top, endPoint: .bottom)
func comic(_ text: String, _ size: CGFloat) -> some View {
    Text(text).font(.system(size: size, weight: .black)).italic().foregroundStyle(gold)
        .shadow(color: .black, radius: 0, x: 3, y: 3).shadow(color: .purple, radius: 8)
        .lineLimit(1).minimumScaleFactor(0.5)
}

struct SelectView: View {
    let go: (Entry, Entry) -> Void
    @State private var me = 0
    @State private var foe = 1
    @State private var choosingFoe = false
    @State private var preview = SCNScene()

    var body: some View {
        ZStack {
            SceneView(scene: preview, options: [.rendersContinuously]).ignoresSafeArea()
            VStack(spacing: 10) {
                comic("JOJO: BIZARRE DESTINY", 30)
                Spacer()
                HStack {
                    tab("YOU: " + name(me), !choosingFoe) { choosingFoe = false; show() }
                    tab("VS: " + name(foe), choosingFoe) { choosingFoe = true; show() }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(roster.indices, id: \.self) { i in
                            tab(name(i), i == (choosingFoe ? foe : me)) {
                                if choosingFoe { foe = i } else { me = i }
                                show()
                            }
                            .frame(width: 112, height: 70)
                        }
                    }
                }
                Button { if !roster.isEmpty { go(roster[me], roster[foe % roster.count]) } } label: {
                    comic("FIGHT!", 40).frame(maxWidth: .infinity, minHeight: 64)
                        .background(Slant().fill(Color(red: 0.6, green: 0.02, blue: 0.15)))
                        .overlay(Slant().stroke(gold, lineWidth: 3))
                        .shadow(color: .red, radius: 12)
                }
            }
            .padding(12)
        }
        .onAppear(perform: show)
    }
    func name(_ i: Int) -> String { roster.indices.contains(i) ? roster[i].name : "" }
    func tab(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title.uppercased()).font(.system(size: 12, weight: .black)).italic().foregroundColor(.white)
                .lineLimit(3).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Slant().fill(on ? Color.purple : Color.black.opacity(0.65)))
                .overlay(Slant().stroke(on ? Color.yellow : Color.purple, lineWidth: 2))
        }
        .frame(maxHeight: 70)
    }
    func show() {
        let i = choosingFoe ? foe : me
        guard roster.indices.contains(i) else { return }
        let (scene, camera) = stage()
        camera.position = SCNVector3(0, 1.2, 4.6); camera.look(at: SCNVector3(0, 0.9, 0))
        let n = modelNode(roster[i])
        Rig(n, roster[i]).apply(stance)
        n.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 9)))
        scene.rootNode.addChildNode(n)
        preview = scene
    }
}

struct FightView: View {
    @ObservedObject var match: Match
    let exit: () -> Void

    var body: some View {
        ZStack {
            SceneView(scene: match.scene, options: [.rendersContinuously]).ignoresSafeArea()
            if match.stopped > 0 { Color.purple.opacity(0.3).ignoresSafeArea().allowsHitTesting(false) }
            VStack(spacing: 6) {
                HStack(alignment: .top, spacing: 4) {
                    side(0, match.a)
                    Text("\(match.clock / 60)").font(.system(size: 20, weight: .black).monospacedDigit()).foregroundStyle(gold)
                        .frame(width: 48, height: 48)
                        .background(Rectangle().fill(Color.black.opacity(0.8)).rotationEffect(.degrees(45)).padding(6))
                    side(1, match.b)
                }
                HStack {
                    Spacer()
                    Button { match.paused = true } label: { Image(systemName: "pause.fill").foregroundColor(.white).padding(10).background(Circle().fill(Color.black.opacity(0.5))) }
                }
                comic(match.banner, 44).id(match.banner).transition(.scale(scale: 2.2).combined(with: .opacity))
                    .animation(.spring(response: 0.25), value: match.banner)
                if match.a.combo > 1 { comic("\(match.a.combo) HITS!", 24).frame(maxWidth: .infinity, alignment: .leading) }
                Spacer()
                if match.over { Button(action: exit) { comic("CONTINUE", 28) } }
                controls
            }
            .padding(.horizontal, 10)
        }
        .sheet(isPresented: $match.paused) { MoveList(kit: match.kits[0], limbs: match.limbCount, quit: exit) }
        .onAppear { match.start() }
        .onDisappear { match.stop() }
    }
    func side(_ i: Int, _ f: Fighter) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ZStack(alignment: .leading) {
                Slant().fill(Color.black.opacity(0.75))
                GeometryReader { g in
                    Slant().fill(Color.red).frame(width: g.size.width * CGFloat(match.trail[i] / 1000))
                    Slant().fill(gold).frame(width: g.size.width * CGFloat(f.hp / 1000))
                }
                Slant().stroke(gold, lineWidth: 2)
            }
            .frame(height: 18)
            Slant().fill(Color.cyan).frame(width: CGFloat(max(0, f.guardGauge)), height: 5)
            Text(roster.isEmpty ? "" : (i == 0 ? "P1 " : "CPU ") + String(repeating: "◆", count: match.wins[i]))
                .font(.caption.weight(.black)).italic().foregroundColor(.yellow)
        }
        .scaleEffect(x: i == 0 ? 1 : -1, y: 1)
        .overlay(alignment: .bottomTrailing) { if i == 1 { Text("\(match.wins[1])").font(.caption.bold()) } }
    }
    var controls: some View {
        let k = match.kits[0], m = match.a.meter
        return HStack(alignment: .bottom) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Pad("◀", .gray, 58) { match.a.walk = $0 ? -1 : 0 }
                    Pad("▶", .gray, 58) { match.a.walk = $0 ? 1 : 0 }
                }
                HStack(spacing: 6) {
                    Pad("GRD", .blue, 48) { match.a.guarding = $0 }
                    Pad("DGE", .teal, 48) { if $0 { match.dodge() } }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 5) {
                    if let time = k.time { Pad("TIME", .indigo, 42, ready: m >= 100) { if $0 { match.a.attack(time) } } }
                    Pad("FC", .mint, 42, ready: m >= 100) { if $0 { match.a.flashCancel() } }
                    Pad("HHA", .orange, 42, ready: m >= 100) { if $0 { match.a.attack(k.hha) } }
                    Pad("GHA", .red, 42, ready: m >= 200) { if $0 { match.a.attack(k.gha) } }
                }
                HStack(spacing: 6) {
                    Pad("RISE", .brown, 46) { if $0 { match.a.attack(k.rise) } }
                    Pad("RUSH", .pink, 46) { if $0 { match.a.attack(k.rush) } }
                    Pad("SP", .purple, 46) { if $0 { match.a.attack(k.special) } }
                }
                HStack(spacing: 8) {
                    Pad("L", .green, 56) { if $0 { match.a.attack(jab) } }
                    Pad("M", .yellow, 60) { if $0 { match.a.attack(mid) } }
                    Pad("H", .red, 66) { if $0 { match.a.attack(big) } }
                }
                ProgressSlant(value: CGFloat(m / 300))
            }
        }
    }
}

struct ProgressSlant: View {
    let value: CGFloat
    var body: some View {
        ZStack(alignment: .leading) {
            Slant().fill(Color.black.opacity(0.7))
            Slant().fill(Color.purple).frame(width: 190 * value)
            Slant().stroke(gold, lineWidth: 1.5)
        }
        .frame(width: 190, height: 10)
    }
}

struct Pad: View {
    let title: String, color: Color, size: CGFloat
    var ready = false
    let action: (Bool) -> Void
    @GestureState private var down = false
    init(_ title: String, _ color: Color, _ size: CGFloat, ready: Bool = false, action: @escaping (Bool) -> Void) {
        self.title = title; self.color = color; self.size = size; self.ready = ready; self.action = action
    }
    var body: some View {
        Text(title).font(.system(size: size * 0.26, weight: .black)).italic().foregroundColor(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(color.opacity(down ? 0.95 : 0.45)))
            .overlay(Circle().stroke(ready ? Color.yellow : Color.white.opacity(0.5), lineWidth: ready ? 3 : 1))
            .shadow(color: ready ? .yellow : .clear, radius: 8)
            .scaleEffect(down ? 0.9 : 1)
            .gesture(DragGesture(minimumDistance: 0).updating($down) { _, s, _ in s = true })
            .onChange(of: down) { action($0) }
    }
}

struct MoveList: View {
    let kit: Kit
    let limbs: Int
    let quit: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            Section("Moves") {
                Text("L, L, L: Easy Beat auto-combo")
                Text("L → M → H → Special / Rise → Rush → HHA → GHA on hit")
                Text("Special: \(kit.special.name)")
                Text("Rise (launcher): \(kit.rise.name)")
                Text("Rush: \(kit.rush.name)")
                Text("HHA, 1 bar: \(kit.hha.name)")
                Text("GHA, 2 bars: \(kit.gha.name)")
                if let t = kit.time { Text("Time, 1 bar: \(t.name)") }
                Text("FC, 1 bar: cancel your move")
                Text("Dodge as an attack comes: Stylish Evade")
            }
            Text("Animated limbs on your fighter: \(limbs)")
            Button("Resume") { dismiss() }
            Button("Quit", role: .destructive, action: quit)
        }
    }
}
