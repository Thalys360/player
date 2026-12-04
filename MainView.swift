import SwiftUI

struct MainView: View {
    @EnvironmentObject var engine: PlayerEngine
    @EnvironmentObject var library: Library
    @State private var sheet: Sheet?

    enum Sheet: String, Identifiable {
        case library, eq, analyzer, settings
        var id: String { rawValue }
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 12) {
                Text("THARLYAN PLAYER")
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .foregroundColor(Color.gold)
                    .frame(height: 30)

                HStack(alignment: .top, spacing: 12) {
                    MasterPanel()
                        .frame(width: 138)
                    PlayerPanel(onFiles: { sheet = .library })
                        .frame(maxWidth: .infinity)
                }
                .frame(height: max(380, geo.size.height - 230))

                TransportRow()

                HStack(spacing: 10) {
                    BottomTile(title: "EQ", icon: "slider.vertical.3") { sheet = .eq }
                    BottomTile(title: "ANALISADOR", icon: "waveform") { sheet = .analyzer }
                    BottomTile(title: "CONFIG", icon: "gearshape.fill") { sheet = .settings }
                }
            }
            .padding(.horizontal, 14)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.10, blue: 0.11), Color.black],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .library: LibraryView()
                case .eq: EQView()
                case .analyzer: AnalyzerView(meters: engine.meters)
                case .settings: SettingsView()
                }
            }
            .environmentObject(engine)
            .environmentObject(library)
            .preferredColorScheme(.dark)
        }
    }
}

// MARK: - Master (fader + VU)

struct MasterPanel: View {
    @EnvironmentObject var engine: PlayerEngine

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "speaker.wave.2.fill")
                Text("MASTER").font(.system(size: 15, weight: .heavy))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))

            HStack(spacing: 4) {
                MasterFader(value: $engine.masterDB)
                MeterColumns(meters: engine.meters)
            }
            .frame(maxHeight: .infinity)

            dbLabel
        }
        .padding(10)
        .panel()
    }

    private var dbLabel: some View {
        let v = engine.masterDB
        let s = v <= -50 ? "-∞" : (v > 0 ? "+\(Int(v))" : "\(Int(v))")
        return (Text(s).font(.system(size: 32, weight: .black, design: .rounded))
                + Text(" dB").font(.system(size: 14, weight: .heavy)))
            .foregroundColor(.white)
    }
}

struct MasterFader: View {
    @Binding var value: Double
    private let range: ClosedRange<Double> = -50...10
    private let knobH: CGFloat = 46

    var body: some View {
        GeometryReader { g in
            let travel = max(1, g.size.height - knobH)
            let frac = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .topLeading) {
                ForEach(Array(stride(from: 10, through: -50, by: -5)), id: \.self) { db in
                    let f = (Double(db) + 50) / 60
                    Text(db > 0 ? "+\(db)" : "\(db)")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.gray)
                        .position(x: 14, y: knobH / 2 + CGFloat(1 - f) * travel)
                }
                Capsule()
                    .fill(Color.white.opacity(0.15))
                    .frame(width: 6, height: travel)
                    .position(x: 48, y: knobH / 2 + travel / 2)
                RoundedRectangle(cornerRadius: 8)
                    .fill(LinearGradient(colors: [Color.white.opacity(0.95), Color.gray], startPoint: .top, endPoint: .bottom))
                    .frame(width: 40, height: knobH)
                    .overlay(
                        VStack(spacing: 4) {
                            Rectangle().fill(Color.black.opacity(0.5)).frame(height: 1.5)
                            Rectangle().fill(Color.black.opacity(0.5)).frame(height: 1.5)
                            Rectangle().fill(Color.black.opacity(0.5)).frame(height: 1.5)
                        }
                        .padding(.horizontal, 8)
                    )
                    .position(x: 48, y: knobH / 2 + CGFloat(1 - frac) * travel)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { v in
                    let f = Double(1 - min(max((v.location.y - knobH / 2) / travel, 0), 1))
                    value = (range.lowerBound + f * (range.upperBound - range.lowerBound)).rounded()
                }
            )
        }
        .frame(width: 66)
    }
}

struct MeterColumns: View {
    @ObservedObject var meters: Meters

    var body: some View {
        HStack(spacing: 3) {
            VUBar(db: meters.left)
            VUBar(db: meters.right)
        }
        .frame(width: 30)
    }
}

struct VUBar: View {
    let db: Float
    private let segments = 30

    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<segments, id: \.self) { row in
                let idx = segments - 1 - row
                let level = -50 + 60 * Float(idx) / Float(segments - 1)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(segmentColor(level))
            }
        }
    }

    private func segmentColor(_ level: Float) -> Color {
        if db >= level {
            if level > 0 { return Color.red }
            if level > -8 { return Color.yellow }
            return Color.green
        }
        return Color(red: 0.25, green: 0.35, blue: 0.60).opacity(0.5)
    }
}

// MARK: - Painel do player

struct PlayerPanel: View {
    @EnvironmentObject var engine: PlayerEngine
    @EnvironmentObject var library: Library
    let onFiles: () -> Void

    @State private var scrubbing = false
    @State private var scrubValue: Double = 0

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(Color.gold).frame(width: 10, height: 10)
                Text("USB").font(.system(size: 17, weight: .heavy)).foregroundColor(.white)
                Spacer()
                Circle().fill(engine.online ? Color.green : Color.red).frame(width: 9, height: 9)
                Text(engine.online ? "ONLINE" : "OFFLINE")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.gray)
            }

            ArtworkView(image: engine.artwork)

            folderRow

            titleBlock

            VStack(spacing: 2) {
                Slider(
                    value: Binding(
                        get: { scrubbing ? scrubValue : engine.currentTime },
                        set: { scrubValue = $0 }
                    ),
                    in: 0...max(engine.duration, 1),
                    onEditingChanged: { editing in
                        if editing {
                            scrubbing = true
                            scrubValue = engine.currentTime
                        } else {
                            engine.seek(to: scrubValue)
                            scrubbing = false
                        }
                    }
                )
                .tint(Color.gold)
                HStack {
                    Text(fmt(scrubbing ? scrubValue : engine.currentTime))
                    Spacer()
                    Text(fmt(engine.duration))
                }
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(Color.gold)
            }

            Button(action: onFiles) {
                HStack(spacing: 8) {
                    Image(systemName: "folder")
                    Text("ARQUIVOS").font(.system(size: 14, weight: .heavy))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
            }
        }
        .padding(12)
        .panel()
    }

    private var folderRow: some View {
        HStack {
            circleButton("chevron.left") { moveFolder(-1) }
            Text((engine.current?.folder ?? "SEM PASTA").uppercased())
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundColor(.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
            circleButton("chevron.right") { moveFolder(1) }
        }
    }

    private func circleButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Color.gold)
                .frame(width: 30, height: 30)
                .overlay(Circle().stroke(Color.gold, lineWidth: 1.5))
        }
    }

    private var titleBlock: some View {
        VStack(spacing: 2) {
            HStack(alignment: .top, spacing: 6) {
                Text(engine.current?.title ?? "NENHUMA MÚSICA")
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                if let t = engine.current {
                    Button {
                        library.toggleFavorite(t)
                    } label: {
                        Image(systemName: library.isFavorite(t) ? "heart.fill" : "heart")
                            .foregroundColor(Color.gold)
                    }
                }
            }
            Text(subtitle)
                .font(.system(size: 12, weight: .heavy))
                .foregroundColor(Color.gold)
                .lineLimit(1)
        }
        .frame(height: 62)
    }

    private var subtitle: String {
        if let e = engine.errorMessage { return e }
        if let t = engine.current { return (t.artist.isEmpty ? "USB / PENDRIVE" : t.artist).uppercased() }
        return "TOQUE EM ARQUIVOS"
    }

    private func moveFolder(_ d: Int) {
        let f = library.folders
        guard !f.isEmpty else { return }
        let cur = engine.current.flatMap { f.firstIndex(of: $0.folder) } ?? (d > 0 ? -1 : 0)
        let n = (cur + d + f.count) % f.count
        let list = library.tracks(inFolder: f[n])
        if !list.isEmpty { engine.play(tracks: list, at: 0) }
    }
}

// MARK: - Controles

struct TransportRow: View {
    @EnvironmentObject var engine: PlayerEngine

    var body: some View {
        HStack(spacing: 10) {
            ControlButton(systemName: "shuffle", active: engine.shuffle) { engine.toggleShuffle() }
            ControlButton(systemName: "backward.fill") { engine.previous() }
            Button {
                engine.togglePlay()
            } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30, weight: .black))
                    .foregroundColor(Color.gold)
                    .frame(width: 76, height: 76)
                    .background(Circle().fill(Color.black.opacity(0.5)))
                    .overlay(Circle().stroke(Color.gold, lineWidth: 2.5))
            }
            ControlButton(systemName: "forward.fill") { engine.next() }
            ControlButton(
                systemName: engine.repeatMode == .one ? "repeat.1" : "repeat",
                active: engine.repeatMode != .off
            ) { engine.toggleRepeat() }
        }
    }
}

struct BottomTile: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 22, weight: .bold))
                Text(title).font(.system(size: 11, weight: .heavy))
            }
            .foregroundColor(Color.gold)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.4)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gold.opacity(0.9), lineWidth: 1.5))
        }
    }
}
