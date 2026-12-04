import SwiftUI
import UIKit

extension Color {
    static let gold = Color(red: 0.97, green: 0.78, blue: 0.05)
}

func fmt(_ t: Double) -> String {
    let s = Int(max(0, t.isFinite ? t : 0))
    return String(format: "%02d:%02d", s / 60, s % 60)
}

struct PanelModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 22).fill(Color.black.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.gold.opacity(0.85), lineWidth: 1.5))
    }
}

extension View {
    func panel() -> some View {
        modifier(PanelModifier())
    }
}

struct ControlButton: View {
    let systemName: String
    var active: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(active ? Color.black : Color.gold)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(RoundedRectangle(cornerRadius: 14).fill(active ? Color.gold : Color.black.opacity(0.4)))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gold, lineWidth: 1.5))
        }
    }
}

/// As três listras (símbolo de áudio) usadas quando a música não tem capa.
struct BarsIcon: View {
    private let heights: [CGFloat] = [0.45, 1.0, 0.65]

    var body: some View {
        GeometryReader { g in
            HStack(alignment: .center, spacing: g.size.width * 0.1) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule()
                        .fill(Color.gold)
                        .frame(width: g.size.width * 0.16, height: g.size.height * heights[i])
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }
}

struct ArtworkView: View {
    let image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let img = image {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [Color(red: 0.05, green: 0.14, blue: 0.40), Color(red: 0.02, green: 0.06, blue: 0.22)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        BarsIcon().padding(36)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.gold, lineWidth: 2))
    }
}

struct VerticalSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        GeometryReader { g in
            let knob: CGFloat = 26
            let travel = max(1, g.size.height - knob)
            let frac = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack {
                Capsule()
                    .fill(Color.white.opacity(0.15))
                    .frame(width: 5)
                Circle()
                    .fill(Color.gold)
                    .frame(width: knob, height: knob)
                    .position(x: g.size.width / 2, y: knob / 2 + CGFloat(1 - frac) * travel)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { v in
                    let f = Double(1 - min(max((v.location.y - knob / 2) / travel, 0), 1))
                    value = (range.lowerBound + f * (range.upperBound - range.lowerBound)).rounded()
                }
            )
        }
    }
}
