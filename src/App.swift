import SwiftUI
import SceneKit
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        .landscape
    }
}

@main struct JoJoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
        .shadow(color: .black, radius: 0, x: 2, y: 2).shadow(color: .purple, radius: 6)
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
            VStack(spacing: 8) {
                HStack {
                    comic("JOJO: BIZARRE DESTINY", 22)
                    Spacer()
                    HStack(spacing: 6) {
                        tab("YOU: " + name(me), !choosingFoe) { choosingFoe = false; show() }
                            .frame(width: 170, height: 34)
                        tab("VS: " + name(foe), choosingFoe) { choosingFoe = true; show() }
                            .frame(width: 170, height: 34)
                    }
                }
                Spacer()
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(roster.indices, id: \.self) { i in
                                tab(name(i), i == (choosingFoe ? foe : me)) {
                                    if choosingFoe { foe = i } else { me = i }
                                    show()
                                }
                                .frame(width: 102, height: 48)
                            }
                        }
                    }
                    Button { if !roster.isEmpty { go(roster[me], roster[foe % roster.count]) } } label: {
                        comic("FIGHT!", 26).frame(width: 148, height: 48)
                            .background(Slant().fill(Color(red: 0.6, green: 0.02, blue: 0.15)))
                            .overlay(Slant().stroke(gold, lineWidth: 2.5))
                            .shadow(color: .red, radius: 10)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .onAppear(perform: show)
    }
    func name(_ i: Int) -> String { roster.indices.contains(i) ? roster[i].name : "" }
    func tab(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title.uppercased()).font(.system(size: 10, weight: .black)).italic().foregroundColor(.white)
                .lineLimit(2).minimumScaleFactor(0.7).padding(.horizontal, 8).padding(.vertical, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Slant().fill(on ? Color.purple : Color.black.opacity(0.65)))
                .overlay(Slant().stroke(on ? Color.yellow : Color.purple, lineWidth: 1.8))
        }
    }
    func show() {
        let i = choosingFoe ? foe : me
        guard roster.indices.contains(i) else { return }
        let (scene, camera) = stage()
        camera.position = SCNVector3(0, 1.15, 5.2); camera.look(at: SCNVector3(0, 0.95, 0))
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
            VStack(spacing: 4) {
                HStack(alignment: .top, spacing: 6) {
                    side(0, match.a)
                    Text("\(match.clock / 60)").font(.system(size: 18, weight: .black).monospacedDigit()).foregroundStyle(gold)
                        .frame(width: 44, height: 44)
                        .background(Rectangle().fill(Color.black.opacity(0.8)).rotationEffect(.degrees(45)).padding(6))
                    side(1, match.b)
                }
                HStack(alignment: .center, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        if match.a.combo > 1 {
                            comic("\(match.a.combo) HITS!", 17)
                                .allowsHitTesting(false)
                        }
                        if !match.moveCallout.isEmpty && match.moveCalloutSide == 0 {
                            calloutBadge(match.moveCallout)
                                .transition(.move(edge: .leading).combined(with: .opacity))
                        }
                    }
                    .frame(minWidth: 120, alignment: .leading)
                    .animation(.easeOut(duration: 0.18), value: match.moveCallout)

                    Spacer()

                    if match.bannerVisible && !match.banner.isEmpty {
                        comic(match.banner, 30)
                            .id(match.banner)
                            .transition(.scale(scale: 1.5).combined(with: .opacity))
                            .allowsHitTesting(false)
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        if !match.moveCallout.isEmpty && match.moveCalloutSide == 1 {
                            calloutBadge(match.moveCallout)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                        Button { match.paused = true } label: {
                            Image(systemName: "pause.fill").font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white).padding(8)
                                .background(Circle().fill(Color.black.opacity(0.55)))
                        }
                    }
                    .frame(minWidth: 120, alignment: .trailing)
                    .animation(.easeOut(duration: 0.18), value: match.moveCallout)
                }
                .animation(.easeOut(duration: 0.22), value: match.bannerVisible)
                Spacer()
                if match.over {
                    Button(action: exit) {
                        comic("CONTINUE", 24)
                            .padding(.horizontal, 18).padding(.vertical, 6)
                            .background(Slant().fill(Color.black.opacity(0.75)))
                            .overlay(Slant().stroke(gold, lineWidth: 2))
                    }
                    .padding(.bottom, 4)
                }
                controls
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)
            .padding(.bottom, 4)
        }
        .sheet(isPresented: $match.paused) { MoveList(kit: match.kits[0], limbs: match.limbCount, quit: exit) }
        .onAppear { match.start() }
        .onDisappear { match.stop() }
    }

    func calloutBadge(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .black)).italic().foregroundColor(.yellow)
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(Slant().fill(Color.black.opacity(0.72)))
            .overlay(Slant().stroke(Color.purple.opacity(0.9), lineWidth: 1.5))
            .allowsHitTesting(false)
    }

    func side(_ i: Int, _ f: Fighter) -> some View {
        let pips = match.wins.indices.contains(i) ? String(repeating: "◆", count: match.wins[i]) : ""
        let labelText = (i == 0 ? "P1" : "CPU") + (pips.isEmpty ? "" : " " + pips)
        return VStack(alignment: i == 0 ? .leading : .trailing, spacing: 3) {
            ZStack(alignment: .leading) {
                Slant().fill(Color.black.opacity(0.75))
                GeometryReader { g in
                    let w = max(CGFloat(0), g.size.width)
                    let trailFrac = CGFloat(max(Float(0), min(Float(1), match.trail[i] / 1000)))
                    let hpFrac = CGFloat(max(Float(0), min(Float(1), f.hp / 1000)))
                    Slant().fill(Color.red).frame(width: w * trailFrac)
                    Slant().fill(gold).frame(width: w * hpFrac)
                }
                Slant().stroke(gold, lineWidth: 2)
            }
            .frame(height: 16)
            .scaleEffect(x: i == 0 ? 1 : -1, y: 1)

            Slant().fill(Color.cyan)
                .frame(width: CGFloat(max(Float(0), f.guardGauge)), height: 4)
                .scaleEffect(x: i == 0 ? 1 : -1, y: 1)

            Text(roster.isEmpty ? "" : labelText)
                .font(.caption2.weight(.black)).italic().foregroundColor(.yellow)
                .lineLimit(1)
        }
    }

    var controls: some View {
        let k = match.kits[0], m = match.a.meter
        return HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Pad("◀", .gray, 54) { match.a.walk = $0 ? -1 : 0 }
                    Pad("▶", .gray, 54) { match.a.walk = $0 ? 1 : 0 }
                }
                HStack(spacing: 8) {
                    Pad("GRD", .blue, 44) { match.a.guarding = $0 }
                    Pad("DGE", .teal, 44) { if $0 { match.dodge() } }
                }
            }
            Spacer(minLength: 12)
            // Dedicated bottom-center slot so the HH meter never overlaps right-side attack buttons.
            VStack(spacing: 2) {
                Text("HH \(Int(m / 100))/3")
                    .font(.system(size: 10, weight: .black).monospacedDigit()).italic().foregroundColor(.yellow)
                ProgressSlant(value: CGFloat(max(Float(0), min(Float(1), m / 300))))
            }
            .padding(.bottom, 4)
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 5) {
                    if let time = k.time { Pad("TIME", .indigo, 38, ready: m >= 100) { if $0 { match.a.attack(time) } } }
                    Pad("FC", .mint, 38, ready: m >= 100) { if $0 { match.a.flashCancel() } }
                    Pad("HHA", .orange, 38, ready: m >= 100) { if $0 { match.a.attack(k.hha) } }
                    Pad("GHA", .red, 38, ready: m >= 200) { if $0 { match.a.attack(k.gha) } }
                }
                HStack(spacing: 6) {
                    Pad("RISE", .brown, 42) { if $0 { match.a.attack(k.rise) } }
                    Pad("RUSH", .pink, 42) { if $0 { match.a.attack(k.rush) } }
                    Pad("SP", .purple, 42) { if $0 { match.a.attack(k.special) } }
                }
                HStack(spacing: 7) {
                    Pad("L", .green, 50) { if $0 { match.a.attack(jab) } }
                    Pad("M", .yellow, 54) { if $0 { match.a.attack(mid) } }
                    Pad("H", .red, 58) { if $0 { match.a.attack(big) } }
                }
            }
        }
    }
}

struct ProgressSlant: View {
    let value: CGFloat
    var body: some View {
        ZStack(alignment: .leading) {
            Slant().fill(Color.black.opacity(0.75))
            Slant().fill(Color.purple).frame(width: 170 * max(0, min(1, value)))
            Slant().stroke(gold, lineWidth: 1.5)
        }
        .frame(width: 170, height: 10)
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
        Text(title).font(.system(size: max(10, size * 0.27), weight: .black)).italic().foregroundColor(.white)
            .minimumScaleFactor(0.6).lineLimit(1)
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
