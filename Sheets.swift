import SwiftUI
import AVKit

// MARK: - Equalizador

struct EQView: View {
    @EnvironmentObject var engine: PlayerEngine
    private let labels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("EQUALIZADOR")
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .foregroundColor(Color.gold)
                Spacer()
                Toggle("", isOn: $engine.eqEnabled)
                    .labelsHidden()
                    .tint(Color.gold)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PlayerEngine.presets) { p in
                        Button {
                            engine.apply(preset: p)
                        } label: {
                            Text(p.name)
                                .font(.system(size: 13, weight: .bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .foregroundColor(engine.presetName == p.name ? Color.black : Color.gold)
                                .background(Capsule().fill(engine.presetName == p.name ? Color.gold : Color.clear))
                                .overlay(Capsule().stroke(Color.gold, lineWidth: 1.2))
                        }
                    }
                }
            }

            HStack(spacing: 4) {
                ForEach(0..<10, id: \.self) { i in
                    VStack(spacing: 6) {
                        Text(String(format: "%+.0f", engine.eqGains[i]))
                            .font(.system(size: 10))
                            .foregroundColor(.gray)
                        VerticalSlider(
                            value: Binding(
                                get: { engine.eqGains[i] },
                                set: { engine.setBand(i, $0) }
                            ),
                            range: -12...12
                        )
                        Text(labels[i])
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color.gold)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity)
            .opacity(engine.eqEnabled ? 1 : 0.4)

            Button("Resetar") {
                engine.apply(preset: PlayerEngine.presets[0])
            }
            .foregroundColor(Color.gold)
        }
        .padding()
        .background(Color.black.ignoresSafeArea())
    }
}

// MARK: - Analisador

struct AnalyzerView: View {
    @ObservedObject var meters: Meters

    var body: some View {
        VStack(spacing: 16) {
            Text("ANALISADOR")
                .font(.system(size: 20, weight: .black, design: .rounded))
                .foregroundColor(Color.gold)

            GeometryReader { g in
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(0..<meters.bands.count, id: \.self) { i in
                        Capsule()
                            .fill(LinearGradient(colors: [Color.gold, Color.orange], startPoint: .top, endPoint: .bottom))
                            .frame(height: max(4, g.size.height * CGFloat(meters.bands[i])))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }

            HStack {
                Text("L  \(Int(meters.left)) dB")
                Spacer()
                Text("R  \(Int(meters.right)) dB")
            }
            .font(.system(size: 13, weight: .semibold, design: .monospaced))
            .foregroundColor(.gray)
        }
        .padding()
        .background(Color.black.ignoresSafeArea())
    }
}

// MARK: - Configurações

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = UIColor.systemYellow
        v.activeTintColor = UIColor.systemYellow
        return v
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct SettingsView: View {
    @EnvironmentObject var engine: PlayerEngine

    var body: some View {
        NavigationStack {
            Form {
                Section("Transições") {
                    VStack(alignment: .leading) {
                        Text("Fade in/out: \(String(format: "%.1f", engine.fadeSeconds)) s")
                        Slider(value: $engine.fadeSeconds, in: 0...5, step: 0.1)
                            .tint(Color.gold)
                    }
                    VStack(alignment: .leading) {
                        Text(engine.crossfadeSeconds == 0
                             ? "Crossfade: desligado"
                             : "Crossfade: \(String(format: "%.1f", engine.crossfadeSeconds)) s")
                        Slider(value: $engine.crossfadeSeconds, in: 0...12, step: 0.5)
                            .tint(Color.gold)
                    }
                }
                Section("Tela") {
                    Toggle("Manter a tela ligada", isOn: $engine.keepAwake)
                        .tint(Color.gold)
                }
                Section("Saída de áudio") {
                    HStack {
                        Text("Escolher saída (Bluetooth, AirPlay...)")
                        Spacer()
                        RoutePicker().frame(width: 44, height: 44)
                    }
                }
                Section("Sobre") {
                    Text("Tharlyan Player 1.0")
                }
            }
            .navigationTitle("Config")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
