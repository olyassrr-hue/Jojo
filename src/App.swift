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
            VStack {
                HStack(alignment: .top) {
                    bars(match.a, match.wins[0])
                    Text("\(match.clock / 60)").font(.title.monospacedDigit().bold())
                    bars(match.b, match.wins[1])
                }
                Text(match.banner).font(.largeTitle.weight(.black).italic()).foregroundColor(.yellow).padding()
                Spacer()
                if match.over { Button("Back to select", action: exit).buttonStyle(.borderedProminent) }
                ProgressView(value: Double(match.a.meter), total: 300).tint(.purple)
                HStack {
                    hold("◀") { match.a.walk = $0 ? -1 : 0 }
                    hold("▶") { match.a.walk = $0 ? 1 : 0 }
                    hold("Guard") { match.a.guarding = $0 }
                    hold("Dodge") { if $0 && match.a.dodge == 0 && match.a.stun == 0 { match.a.dodge = 22; match.a.move = nil } }
                }
                HStack {
                    hold("L") { if $0 { match.a.attack(light) } }
                    hold("M") { if $0 { match.a.attack(medium) } }
                    hold("H") { if $0 { match.a.attack(heavy) } }
                    hold("HHA") { if $0 { match.a.attack(hha) } }
                }
            }
            .padding(10)
        }
        .onAppear { match.start() }
        .onDisappear { match.stop() }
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
