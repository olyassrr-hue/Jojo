import SwiftUI
import SceneKit
import UIKit

/// Lock the app to landscape (left and right) at the UIKit level too.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        .landscape
    }
}

func lockLandscape() {
    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
    scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
    scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
}

@main struct JoJoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        WindowGroup {
            Root()
                .preferredColorScheme(.dark)
                .persistentSystemOverlays(.hidden)
                .onAppear { lockLandscape() }
        }
    }
}

struct Root: View {
    @State private var match: Match?
    var body: some View {
        if let m = match { FightView(match: m) { match = nil } }
        else { SelectView { match = Match($0, $1) }.onAppear { lockLandscape() } }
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
    @State private var limbs = 0

    var body: some View {
        ZStack {
            SceneView(scene: preview, options: [.rendersContinuously]).ignoresSafeArea()
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    comic("JOJO: BIZARRE DESTINY", 26)
                    HStack(spacing: 6) {
                        tab("YOU: " + name(me), !choosingFoe) { choosingFoe = false; show() }
                        tab("VS: " + name(foe), choosingFoe) { choosingFoe = true; show() }
                    }
                    .frame(height: 54)
                    if foe == me { Text("Pick a different opponent").font(.system(size: 10, weight: .bold)).foregroundColor(.orange) }
                    Button { if !roster.isEmpty && me != foe { go(roster[me], roster[foe]) } } label: {
                        comic("FIGHT!", 34).frame(maxWidth: .infinity, minHeight: 52)
                            .background(Slant().fill(Color(red: 0.6, green: 0.02, blue: 0.15)))
                            .overlay(Slant().stroke(gold, lineWidth: 3))
                            .shadow(color: .red, radius: 12)
                    }
                    .disabled(roster.isEmpty || me == foe)
                    Text("PLAYER MODEL ANIMATED LIMBS: \(limbs)")
                        .font(.system(size: 10, weight: .black)).foregroundColor(.cyan)
                }
                .frame(width: 300)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        ForEach(roster.indices, id: \.self) { i in
                            Button {
                                if choosingFoe {
                                    if i != me { foe = i }
                                } else {
                                    if i != foe { me = i }
                                }
                                show()
                            } label: {
                                HStack {
                                    Text(name(i)).font(.system(size: 11, weight: .black)).italic()
                                        .foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.6)
                                    Spacer(minLength: 4)
                                    if i == me { Text("P1").font(.system(size: 9, weight: .black)).foregroundColor(.yellow) }
                                    if i == foe { Text("CPU").font(.system(size: 9, weight: .black)).foregroundColor(.cyan) }
                                }
                                .padding(.horizontal, 8).padding(.vertical, 6)
                                .frame(width: 210)
                                .background(Slant().fill(i == (choosingFoe ? foe : me) ? Color.purple : Color.black.opacity(0.65)))
                                .overlay(Slant().stroke(i == (choosingFoe ? foe : me) ? Color.yellow : Color.purple, lineWidth: 2))
                            }
                        }
                    }
                }
                .frame(maxHeight: 230)
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 10)
        }
        .onAppear(perform: show)
    }
    func name(_ i: Int) -> String { roster.indices.contains(i) ? roster[i].name : "" }
    func tab(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title.uppercased()).font(.system(size: 11, weight: .black)).italic().foregroundColor(.white)
                .lineLimit(2).minimumScaleFactor(0.6).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Slant().fill(on ? Color.purple : Color.black.opacity(0.65)))
                .overlay(Slant().stroke(on ? Color.yellow : Color.purple, lineWidth: 2))
        }
    }
    func show() {
        let i = choosingFoe ? foe : me
        guard roster.indices.contains(i) else { return }
        let (scene, camera) = stage()
        camera.position = SCNVector3(0, 1.3, 4.8)
        camera.look(at: SCNVector3(0, 0.95, 0))
        let n = modelNode(roster[i])
        let rig = Rig(n, roster[i])
        rig.apply(stance)
        limbs = rig.limbCount
        n.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 9)))
        scene.rootNode.addChildNode(n)
        preview = scene
    }
}
