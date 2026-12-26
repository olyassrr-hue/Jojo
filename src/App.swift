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

struct SelectView: View {
    let go: (Entry, Entry) -> Void
    @State private var me = 0
    @State private var foe = 1
    @State private var preview = SCNScene()

    var body: some View {
        VStack {
            Text("JOJO: BIZARRE DESTINY").font(.title2.weight(.black).italic()).foregroundColor(.yellow)
            SceneView(scene: preview).frame(maxHeight: .infinity)
            picker("You", $me)
            picker("Opponent", $foe)
            Button("Fight") { go(roster[me], roster[foe % roster.count]) }
                .font(.title.bold()).buttonStyle(.borderedProminent).disabled(roster.isEmpty)
        }
        .padding()
        .onAppear(perform: show)
        .onChange(of: me) { _ in show() }
    }
    func picker(_ title: String, _ value: Binding<Int>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Picker(title, selection: value) {
                ForEach(roster.indices, id: \.self) { Text(roster[$0].name).tag($0) }
            }
        }
    }
    func show() {
        guard !roster.isEmpty else { return }
        let (scene, _) = stage()
        let n = modelNode(roster[me])
        n.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 8)))
        scene.rootNode.addChildNode(n)
        preview = scene
    }
}

struct FightView: View {
    @ObservedObject var match: Match
    let exit: () -> Void

    var body: some View {
        ZStack {
            SceneView(scene: match.scene).ignoresSafeArea()
            if match.stopped > 0 { Color.purple.opacity(0.3).ignoresSafeArea().allowsHitTesting(false) }
            VStack {
                HStack(alignment: .top) {
                    bars(match.a, match.wins[0])
                    Text("\(match.clock / 60)").font(.title.monospacedDigit().bold())
                    bars(match.b, match.wins[1])
                }
                Text(match.banner).font(.largeTitle.weight(.black).italic()).foregroundColor(.yellow).padding()
                Spacer()
                if match.over { Button("Back to select", action: exit).buttonStyle(.borderedProminent) }
                Button("Pause / Moves") { match.paused = true }.font(.caption)
                ProgressView(value: Double(match.a.meter), total: 300).tint(.purple)
                controls
            }
            .padding(10)
        }
        .sheet(isPresented: $match.paused) { MoveList(kit: match.kits[0], quit: exit) }
        .onAppear { match.start() }
        .onDisappear { match.stop() }
    }
    var controls: some View {
        let k = match.kits[0]
        return VStack {
            HStack {
                hold("◀") { match.a.walk = $0 ? -1 : 0 }
                hold("▶") { match.a.walk = $0 ? 1 : 0 }
                hold("Guard") { match.a.guarding = $0 }
                hold("Dodge") { if $0 { match.dodge() } }
            }
            HStack {
                hold("L") { if $0 { match.a.attack(jab) } }
                hold("M") { if $0 { match.a.attack(mid) } }
                hold("H") { if $0 { match.a.attack(big) } }
                hold("Special") { if $0 { match.a.attack(k.special) } }
                hold("Rise") { if $0 { match.a.attack(k.rise) } }
            }
            HStack {
                hold("Rush") { if $0 { match.a.attack(k.rush) } }
                hold("FC") { if $0 { match.a.flashCancel() } }
                hold("HHA") { if $0 { match.a.attack(k.hha) } }
                hold("GHA") { if $0 { match.a.attack(k.gha) } }
                if let time = k.time { hold("Time") { if $0 { match.a.attack(time) } } }
            }
        }
    }
    func bars(_ f: Fighter, _ wins: Int) -> some View {
        VStack {
            ProgressView(value: Double(f.hp), total: 1000).tint(.green)
            ProgressView(value: Double(max(0, f.guardGauge)), total: 100).tint(.cyan)
            Text(String(repeating: "★", count: wins)).foregroundColor(.yellow)
        }
    }
    func hold(_ title: String, _ action: @escaping (Bool) -> Void) -> some View {
        HoldButton(title: title, action: action)
    }
}

struct HoldButton: View {
    let title: String
    let action: (Bool) -> Void
    @GestureState private var down = false
    var body: some View {
        Text(title).font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(down ? Color.orange : Color.white.opacity(0.18))
            .cornerRadius(10)
            .gesture(DragGesture(minimumDistance: 0).updating($down) { _, s, _ in s = true })
            .onChange(of: down) { action($0) }
    }
}

struct MoveList: View {
    let kit: Kit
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
            Button("Resume") { dismiss() }
            Button("Quit", role: .destructive, action: quit)
        }
    }
}
