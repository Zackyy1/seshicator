#if DEBUG
import ClaudicatorCore
import SwiftUI

/// A MacBook at real scale (1512×982 pt screen, 185×32 pt notch): bezel, wallpaper, a neutral menu bar,
/// the live island in the notch, and a terminal running Claude Code.
struct PromoDesktop: View {
    static let size = CGSize(width: 1512, height: 982)
    static let notchSize = CGSize(width: 185, height: 32)
    static let bezel: CGFloat = 22

    let director: PromoDirector

    var body: some View {
        ZStack(alignment: .top) {
            Wallpaper()
            MenuBar()
            PromoTerminal(lines: director.term, typing: director.typing, elapsed: director.elapsed)
                .frame(width: 1040, height: 660)
                .position(x: Self.size.width / 2, y: 120 + 330)
            Color.black.opacity(director.camera.dim).allowsHitTesting(false)
            NotchShape(bottomRadius: 10).fill(.black).frame(width: Self.notchSize.width, height: Self.notchSize.height)
            NotchRootView(store: director.store, focus: director.focus, ui: director.ui)
                .frame(width: Self.size.width, height: 760, alignment: .top)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .background(alignment: .top) { LaptopBody() }
    }
}

/// Black bezel around the screen and a slim aluminium base, drawn behind the desktop.
private struct LaptopBody: View {
    var body: some View {
        let bezel = PromoDesktop.bezel
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color(hex: 0x050505))
                .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(Color(white: 0.32), lineWidth: 3))
                .frame(width: PromoDesktop.size.width + 2 * bezel, height: PromoDesktop.size.height + 2 * bezel)
            UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.78), Color(white: 0.52)], startPoint: .top, endPoint: .bottom))
                .frame(width: PromoDesktop.size.width * 1.14, height: 30)
                .overlay(alignment: .top) {
                    UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10)
                        .fill(Color(white: 0.4)).frame(width: 220, height: 10)
                }
        }
        .offset(y: -bezel)
    }
}

private struct Wallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1D1430), Color(hex: 0x5A2A3A), Color(hex: 0xC2643F)],
                           startPoint: .top, endPoint: .bottom)
            Circle().fill(Color(hex: 0xF0A060).opacity(0.35)).frame(width: 900).blur(radius: 160).offset(x: 380, y: 300)
            Circle().fill(Color(hex: 0x6A4CC0).opacity(0.35)).frame(width: 800).blur(radius: 170).offset(x: -480, y: -220)
        }
    }
}

/// Neutral menu bar: app menus on the left, status icons and a clock on the right. No logos.
private struct MenuBar: View {
    var body: some View {
        HStack(spacing: 22) {
            Text("Terminal").fontWeight(.bold)
            ForEach(["Shell", "Edit", "View", "Window", "Help"], id: \.self) { Text($0) }
            Spacer()
            Image(systemName: "wifi")
            Image(systemName: "battery.75percent")
            Text("Tue 14:32")
        }
        .font(.system(size: 15))
        .foregroundStyle(.white.opacity(0.92))
        .padding(.horizontal, 22)
        .frame(height: PromoDesktop.notchSize.height)
        .background(.black.opacity(0.25))
    }
}

/// A terminal window: shows the transcript and, while typing, the prompt being typed.
struct PromoTerminal: View {
    static let visibleLines = 13

    let lines: [TermLine]
    let typing: Typing?
    let elapsed: TimeInterval

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleBar
            VStack(alignment: .leading, spacing: 14) {
                ForEach(lines.suffix(Self.visibleLines)) { line in
                    Text(line.text)
                        .foregroundStyle(color(line.style))
                        .fontWeight(line.style == .accent ? .bold : .regular)
                        .lineLimit(1)
                }
                if let typing { inputLine(typing) }
            }
            .font(.system(size: 24, design: .monospaced))
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: 0x141210).opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.5), radius: 50, y: 24)
    }

    private var titleBar: some View {
        HStack(spacing: 10) {
            ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { Circle().fill(Color(hex: UInt32($0))).frame(width: 15, height: 15) }
            Spacer()
            Text("shop-app — claude").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.tertiaryText)
            Spacer()
            Color.clear.frame(width: 65)
        }
        .padding(.horizontal, 20)
        .frame(height: 46)
        .background(Color(hex: 0x1D1A17))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18, style: .continuous))
    }

    private func inputLine(_ typing: Typing) -> some View {
        let span = max(typing.end - typing.start, 0.01)
        let progress = min(max((elapsed - typing.start) / span, 0), 1)
        let shown = String(typing.text.prefix(Int((Double(typing.text.count) * progress).rounded())))
        let cursor = Int(elapsed * 2.5) % 2 == 0 ? "▌" : " "
        return HStack(spacing: 12) {
            Text("›").foregroundStyle(Theme.claude)
            Text(shown + cursor).foregroundStyle(Theme.primaryText)
        }
    }

    private func color(_ style: TermLine.Style) -> Color {
        switch style {
        case .plain: return Theme.secondaryText
        case .dim: return Theme.tertiaryText
        case .accent: return Theme.claude
        case .bright, .prompt: return Theme.primaryText
        }
    }
}
#endif
