import SwiftUI

/// Landscape arcade battle HUD. All text is laid out normally; only bar fills
/// change alignment for P2 so labels are never mirrored.
struct FightView: View {
    @ObservedObject var match: Match
    let exit: () -> Void

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 700
            let padH: CGFloat = wide ? 46 : 16
            let padV: CGFloat = wide ? 8 : 10
            ZStack {
                SceneView(scene: match.scene, options: [.rendersContinuously]).ignoresSafeArea()
                timeOverlay
                VStack(spacing: 0) {
                    topBar(padH: padH, padV: padV)
                    Spacer(minLength: 0)
                    bottomControls(padH: padH, padV: padV)
                }
                calloutStack(padH: padH)
                if match.training { trainingStrip(padH: padH) }
                if match.a.combo > 1 && !match.training { comboBadge(padH: padH) }
                if match.over && !match.training { gameOver }
                if match.paused { PauseMenu(match: match, exit: exit) }
            }
            .ignoresSafeArea()
        }
        .onAppear { match.start() }
        .onDisappear { match.stop() }
    }

    // MARK: - Top bar

    private func topBar(padH: CGFloat, padV: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 8) {
            FighterBar(name: match.names[0], f: match.a, trail: match.trail[0], wins: match.wins[0], mirrored: false)
            TimerBadge(clock: match.clock, round: match.round)
            FighterBar(name: match.names[1], f: match.b, trail: match.trail[1], wins: match.wins[1], mirrored: true)
            HStack(spacing: 5) {
                CornerButton("pause.fill") { match.pauseTab = .moves; match.paused = true }
                CornerButton("list.bullet") { match.pauseTab = .moves; match.paused = true }
                CornerButton("figure.run") { match.pauseTab = .training; match.paused = true }
            }
        }
        .padding(.horizontal, padH)
        .padding(.top, padV)
    }

    // MARK: - Bottom controls

    private func bottomControls(padH: CGFloat, padV: CGFloat) -> some View {
        let k = match.kits[0]
        let m = match.a.meter
        return HStack(alignment: .bottom) {
            leftCluster
            Spacer(minLength: 12)
            rightCluster(k: k, m: m)
        }
        .padding(.horizontal, padH)
        .padding(.bottom, padV)
    }

    private var leftCluster: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Pad("◀", .gray, 62) { match.a.walk = $0 ? -1 : 0 }
                Pad("▶", .gray, 62) { match.a.walk = $0 ? 1 : 0 }
            }
            HStack(spacing: 8) {
                Pad("DASH", .indigo, 50) { if $0 { match.dash() } }
                Pad("GRD", .blue, 50) { match.a.guarding = $0 }
                Pad("DGE", .teal, 50) { if $0 { match.dodge() } }
            }
        }
    }

    private func rightCluster(k: Kit, m: Float) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            MeterBar(value: CGFloat(min(1, max(0, m / 300))), label: "HH \(Int(m)) / 300")
            HStack(spacing: 7) {
                Pad("RISE", .brown, 44) { if $0 { match.playerAttack(k.rise) } }
                Pad("RUSH", .pink, 44) { if $0 { match.playerAttack(k.rush) } }
                Pad("SP", .purple, 44) { if $0 { match.playerAttack(k.special) } }
            }
            HStack(spacing: 7) {
                Pad("L", .green, 54) { if $0 { match.playerAttack(k.light) } }
                Pad("M", .yellow, 56) { if $0 { match.playerAttack(k.mid) } }
                Pad("H", .red, 60) { if $0 { match.playerAttack(k.heavy) } }
            }
            HStack(spacing: 7) {
                if let t = k.time {
                    Pad("TIME", .indigo, 44, ready: m >= 100) { if $0 { match.playerAttack(t) } }
                }
                Pad("FC", .mint, 44, ready: m >= 100) { if $0 { match.flashCancel() } }
                Pad("HHA", .orange, 44, ready: m >= 100) { if $0 { match.playerAttack(k.hha) } }
                Pad("GHA", .red, 44, ready: m >= 200) { if $0 { match.playerAttack(k.gha) } }
            }
        }
    }

    // MARK: - Overlays

    private func calloutStack(padH: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(match.callouts.suffix(3))) { c in
                CalloutBanner(c: c)
            }
        }
        .padding(.leading, padH)
        .padding(.top, 66)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func comboBadge(padH: CGFloat) -> some View {
        Text("\(match.a.combo) HITS!")
            .font(.system(size: 17, weight: .black)).italic()
            .foregroundStyle(gold)
            .shadow(color: .black, radius: 0, x: 2, y: 2)
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(Slant().fill(Color.black.opacity(0.6)))
            .padding(.trailing, padH)
            .padding(.top, 68)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .allowsHitTesting(false)
    }

    private func trainingStrip(padH: CGFloat) -> some View {
        HStack(spacing: 10) {
            Text("TRAINING").foregroundColor(.cyan)
            Text("F \(match.trainFrame)")
            Text("\(match.trainCombo) HITS")
            Text("\(match.trainDamage) DMG")
            Text("DUMMY: \(match.dummy.rawValue.uppercased())")
            if match.infHP { Text("∞HP") }
            if match.infMeter { Text("∞HH") }
        }
        .font(.system(size: 11, weight: .black).monospacedDigit())
        .foregroundColor(.white)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Capsule().fill(Color.black.opacity(0.68)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 58)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var timeOverlay: some View {
        if let fx = match.timeFX {
            ZStack {
                fx.tint.opacity(0.2).ignoresSafeArea()
                VStack(spacing: 3) {
                    Text(fx.title)
                        .font(.system(size: 26, weight: .black)).italic().foregroundColor(.white)
                        .shadow(color: fx.tint, radius: 12)
                        .shadow(color: .black, radius: 2, x: 2, y: 2)
                    Text(String(format: "%.1f", Double(max(0, fx.frames)) / 60.0))
                        .font(.system(size: 14, weight: .black).monospacedDigit()).foregroundColor(.yellow)
                }
                .padding(.horizontal, 20).padding(.vertical, 6)
                .background(Slant().fill(Color.black.opacity(0.55)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 74)
            }
            .allowsHitTesting(false)
        }
    }

    private var gameOver: some View {
        VStack(spacing: 12) {
            comic(match.wins[0] == match.wins[1] ? "DRAW" : match.wins[0] > match.wins[1] ? "YOU WIN" : "YOU LOSE", 34)
            Button(action: exit) {
                comic("CONTINUE", 20).padding(.horizontal, 26).padding(.vertical, 8)
                    .background(Slant().fill(Color(red: 0.6, green: 0.02, blue: 0.15)))
                    .overlay(Slant().stroke(gold, lineWidth: 2))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.62)))
    }
}

struct FighterBar: View {
    let name: String
    let f: Fighter
    let trail: Float
    let wins: Int
    let mirrored: Bool

    var body: some View {
        VStack(alignment: mirrored ? .trailing : .leading, spacing: 3) {
            ZStack(alignment: mirrored ? .trailing : .leading) {
                Slant().fill(Color.black.opacity(0.78))
                GeometryReader { g in
                    ZStack(alignment: mirrored ? .trailing : .leading) {
                        Slant().fill(Color.red.opacity(0.95))
                            .frame(width: g.size.width * CGFloat(min(1, max(0, trail / 1000))))
                        Slant().fill(gold)
                            .frame(width: g.size.width * CGFloat(min(1, max(0, f.hp / 1000))))
                    }
                }
                Slant().stroke(gold, lineWidth: 2)
            }
            .frame(height: 16)

            GeometryReader { g in
                ZStack(alignment: mirrored ? .trailing : .leading) {
                    Slant().fill(Color.black.opacity(0.65))
                    Slant().fill(f.guardGauge < 25 ? Color.orange : Color.cyan)
                        .frame(width: g.size.width * CGFloat(min(1, max(0, f.guardGauge / 100))))
                }
            }
            .frame(height: 5)
            .frame(maxWidth: 150)
            .frame(maxWidth: .infinity, alignment: mirrored ? .trailing : .leading)

            HStack(spacing: 5) {
                if mirrored {
                    pips
                    label
                } else {
                    label
                    pips
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var label: some View {
        Text(name)
            .font(.system(size: 11, weight: .black)).italic()
            .foregroundColor(.yellow)
            .lineLimit(1).minimumScaleFactor(0.6)
    }

    private var pips: some View {
        ForEach(0..<2, id: \.self) { i in
            Image(systemName: i < wins ? "diamond.fill" : "diamond")
                .font(.system(size: 8))
                .foregroundColor(.yellow)
        }
    }
}

struct TimerBadge: View {
    let clock: Int
    let round: Int
    var body: some View {
        VStack(spacing: 0) {
            Text(String(format: "%02d", max(0, clock / 60)))
                .font(.system(size: 22, weight: .black).monospacedDigit())
                .foregroundStyle(gold)
            Text("ROUND \(round)")
                .font(.system(size: 7, weight: .bold))
                .foregroundColor(.white.opacity(0.75))
        }
        .frame(width: 56, height: 44)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.8)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(gold, lineWidth: 2))
    }
}

struct CornerButton: View {
    let icon: String
    let action: () -> Void
    init(_ icon: String, _ action: @escaping () -> Void) {
        self.icon = icon; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .black))
                .foregroundColor(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.black.opacity(0.62)))
                .overlay(Circle().stroke(Color.yellow.opacity(0.75), lineWidth: 1.5))
        }
    }
}

struct CalloutBanner: View {
    let c: Callout
    var body: some View {
        Text(c.text)
            .font(.system(size: c.style == .superK ? 19 : 13, weight: .black))
            .italic()
            .foregroundStyle(ink)
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 10).padding(.vertical, c.style == .superK ? 5 : 3)
            .background(Slant().fill(Color.black.opacity(0.72)))
            .overlay(Slant().stroke(edge, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.6), radius: 2, x: 1, y: 1)
            .opacity(min(1, Double(c.ttl) / 10))
            .animation(.easeOut(duration: 0.15), value: c.ttl)
    }
    private var edge: Color {
        switch c.style {
        case .superK: return .yellow
        case .special: return .orange
        case .evade: return .cyan
        case .system: return .purple
        case .normal: return Color.white.opacity(0.5)
        }
    }
    private var ink: Color {
        switch c.style {
        case .evade: return .cyan
        case .superK: return .yellow
        default: return .white
        }
    }
}

struct MeterBar: View {
    let value: CGFloat
    let label: String
    var body: some View {
        ZStack(alignment: .trailing) {
            Slant().fill(Color.black.opacity(0.72))
            Slant().fill(LinearGradient(colors: [.purple, .pink], startPoint: .leading, endPoint: .trailing))
                .frame(width: 197 * min(1, max(0, value)))
                .frame(maxWidth: .infinity, alignment: .leading)
            Slant().stroke(gold, lineWidth: 1.5)
            Text(label)
                .font(.system(size: 8, weight: .black).monospacedDigit())
                .foregroundColor(.white)
                .padding(.trailing, 8)
        }
        .frame(width: 197, height: 13)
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
        Text(title)
            .font(.system(size: size * 0.26, weight: .black)).italic()
            .foregroundColor(.white)
            .lineLimit(1).minimumScaleFactor(0.4)
            .frame(width: size, height: size)
            .background(Circle().fill(color.opacity(down ? 0.95 : 0.45)))
            .overlay(Circle().stroke(ready ? Color.yellow : Color.white.opacity(0.5), lineWidth: ready ? 3 : 1))
            .shadow(color: ready ? .yellow : .clear, radius: 8)
            .scaleEffect(down ? 0.9 : 1)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).updating($down) { _, s, _ in s = true })
            .onChange(of: down) { action($0) }
    }
}
