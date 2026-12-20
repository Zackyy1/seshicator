#if DEBUG
import ClaudicatorCore
import SwiftUI

/// The 540×960 stage: a dark backdrop, the MacBook framed by the director's camera, and captions
/// that stay put below it.
struct PromoView: View {
    static let slate = Color(red: 1, green: 0, blue: 1)
    static let captionTop: CGFloat = 680

    let director: PromoDirector

    var body: some View {
        if director.elapsed < 0 {
            Self.slate
        } else {
            ZStack(alignment: .topLeading) {
                Backdrop()
                laptop
                captionBand
                PromoCaption(timeline: director.timeline, elapsed: director.elapsed)
                    .frame(width: PromoStage.size.width, height: 140)
                    .offset(y: Self.captionTop)
                if let chip = director.chip {
                    ChipView(text: chip.text, symbol: chip.symbol)
                        .id(chip.id)
                        .frame(width: PromoStage.size.width)
                        .offset(y: 600)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .frame(width: PromoStage.size.width, height: PromoStage.size.height, alignment: .topLeading)
            .clipped()
        }
    }

    /// The desktop placed so the camera's focus point lands on its target.
    private var laptop: some View {
        let camera = director.camera
        return PromoDesktop(director: director)
            .scaleEffect(camera.scale, anchor: .topLeading)
            .offset(x: camera.target.x - camera.focus.x * camera.scale,
                    y: camera.target.y - camera.focus.y * camera.scale)
    }

    private var captionBand: some View {
        LinearGradient(colors: [.clear, Color(hex: 0x0B0908).opacity(0.94), Color(hex: 0x0B0908).opacity(0.94), .clear],
                       startPoint: .top, endPoint: .bottom)
            .frame(width: PromoStage.size.width, height: 230)
            .offset(y: Self.captionTop - 45)
            .allowsHitTesting(false)
    }
}

private struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x14100D), Color(hex: 0x0A0807)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.claude.opacity(0.18), .clear], center: UnitPoint(x: 0.5, y: 0.42),
                           startRadius: 10, endRadius: 380)
        }
        .frame(width: PromoStage.size.width, height: PromoStage.size.height)
    }
}

/// The current caption chunk, one accent phrase in Claude orange; quick fade between chunks.
private struct PromoCaption: View {
    static let fade: TimeInterval = 0.12

    let timeline: PromoTimeline
    let elapsed: TimeInterval

    var body: some View {
        ZStack {
            ForEach(Array(timeline.lines.enumerated()), id: \.offset) { index, line in
                let opacity = visibility(index)
                if opacity > 0 {
                    styled(line.caption, accent: line.accent)
                        .opacity(opacity)
                        .scaleEffect(0.96 + 0.04 * opacity)
                }
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity)
    }

    private func styled(_ text: String, accent: String) -> Text {
        var attributed = AttributedString(text)
        if !accent.isEmpty, let range = attributed.range(of: accent) { attributed[range].foregroundColor = Theme.claude }
        return Text(attributed)
            .font(.system(size: 40, weight: .heavy))
            .foregroundColor(Theme.primaryText)
    }

    /// A chunk stays up until the next one starts (or the video ends).
    private func visibility(_ index: Int) -> Double {
        let start = timeline.lines[index].start - 0.05
        let end = index + 1 < timeline.lines.count ? timeline.lines[index + 1].start - 0.05 : .infinity
        let fadeIn = min(max((elapsed - start) / Self.fade, 0), 1)
        let fadeOut = min(max((end - elapsed) / Self.fade, 0), 1)
        return min(fadeIn, fadeOut)
    }
}

private struct ChipView: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 22, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .background(Capsule().fill(Theme.claude))
            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }
}
#endif
