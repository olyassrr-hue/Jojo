import SwiftUI

/// Pause overlay with Move List and Training controls. Kept off the live HUD.
struct PauseMenu: View {
    @ObservedObject var match: Match
    let exit: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    comic("PAUSED", 24)
                    HStack(spacing: 6) {
                        tabButton("MOVE LIST", .moves)
                        tabButton("TRAINING", .training)
                    }
                    if match.pauseTab == .moves {
                        ScrollView { VStack(alignment: .leading, spacing: 3) { moveRows } }
                            .frame(maxHeight: 132)
                    } else {
                        trainingPanel
                    }
                    HStack(spacing: 8) {
                        smallButton("RESUME") { match.paused = false }
                        smallButton("QUIT") { exit() }
                    }
                }
                .frame(width: 400, alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    Text("FIGHTERS").font(.system(size: 11, weight: .black)).foregroundColor(.yellow)
                    ForEach(0..<2, id: \.self) { i in
                        Text("\(match.names[i]) — Animated limbs: \(match.limbCounts[i])")
                            .font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                            .lineLimit(2).minimumScaleFactor(0.7)
                    }
                    Text("Pause -> Animated limbs > 0 is required for rigged fighters.")
                        .font(.system(size: 9)).foregroundColor(.gray)
                    Text("Easy Beat: tap L on hit to auto-chain L -> M -> H. Chain on hit into Special / Rise / Rush / HHA / GHA.")
                        .font(.system(size: 9)).foregroundColor(.gray)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 210, alignment: .leading)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.08, green: 0.05, blue: 0.12)).opacity(0.96))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(gold, lineWidth: 2))
        }
    }

    private var moveRows: some View {
        let k = match.kits[0]
        let rows: [(String, String)] = [
            ("L / M / H", "\(k.light.name) -> \(k.mid.name) -> \(k.heavy.name)"),
            ("Easy Beat", "Tap L on hit: auto-chain L -> M -> H"),
            ("Special", k.special.name),
            ("Rise (launcher / anti-air)", k.rise.name),
            ("Rush (barrage)", k.rush.name),
            ("HHA (1 bar)", k.hha.name),
            ("GHA (2 bars)", k.gha.name)
        ]
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { item in
                HStack(alignment: .top, spacing: 6) {
                    Text(item.element.0).font(.system(size: 10, weight: .black)).foregroundColor(.yellow)
                        .frame(width: 150, alignment: .leading)
                    Text(item.element.1).font(.system(size: 10, weight: .semibold)).foregroundColor(.white)
                }
            }
            if let t = k.time {
                HStack(alignment: .top, spacing: 6) {
                    Text("Time (1 bar)").font(.system(size: 10, weight: .black)).foregroundColor(.yellow)
                        .frame(width: 150, alignment: .leading)
                    Text(t.name).font(.system(size: 10, weight: .semibold)).foregroundColor(.white)
                }
            }
            Text("FC (1 bar): Flash Cancel your move. Guard (hold) builds Guard Crush. Dodge as an attack comes: Stylish Evade.")
                .font(.system(size: 9)).foregroundColor(.gray)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var trainingPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Training Mode", isOn: $match.training)
                .toggleStyle(.switch)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
            Picker("Dummy", selection: $match.dummy) {
                ForEach(DummyMode.allCases) { m in Text(m.rawValue).tag(m) }
            }
            .pickerStyle(.segmented)
            .frame(width: 260)
            HStack(spacing: 14) {
                Toggle("Infinite HP", isOn: $match.infHP)
                Toggle("Infinite HH", isOn: $match.infMeter)
            }
            .toggleStyle(.switch)
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(.white)
            HStack(spacing: 8) {
                smallButton("RESET POSITIONS") { match.resetPositions() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }

    private func tabButton(_ title: String, _ tab: PauseTab) -> some View {
        Button { match.pauseTab = tab } label: {
            Text(title)
                .font(.system(size: 11, weight: .black)).foregroundColor(match.pauseTab == tab ? .black : .white)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Slant().fill(match.pauseTab == tab ? Color.yellow : Color.purple.opacity(0.6)))
        }
    }

    private func smallButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .black)).foregroundColor(.white)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Slant().fill(Color.purple.opacity(0.85)))
                .overlay(Slant().stroke(Color.yellow, lineWidth: 1.5))
        }
    }
}
