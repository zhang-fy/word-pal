import AppKit
import SwiftUI

/// 晨读纸感：暖米白底 + 墨褐字 + 墨绿强调 + 琥珀点缀。
enum WordPalTheme {
    static let paper = Color(red: 0.969, green: 0.945, blue: 0.910)       // #F7F1E8
    static let paperRaised = Color(red: 0.988, green: 0.973, blue: 0.949) // #FCF8F2
    static let paperLine = Color(red: 0.88, green: 0.84, blue: 0.78)
    static let ink = Color(red: 0.173, green: 0.141, blue: 0.106)         // #2C241B
    static let inkMuted = Color(red: 0.43, green: 0.38, blue: 0.33)
    static let forest = Color(red: 0.176, green: 0.416, blue: 0.310)      // #2D6A4F
    static let forestSoft = Color(red: 0.176, green: 0.416, blue: 0.310).opacity(0.14)
    static let amber = Color(red: 0.769, green: 0.510, blue: 0.227)       // #C4823A
    static let amberSoft = Color(red: 0.769, green: 0.510, blue: 0.227).opacity(0.16)
    static let danger = Color(red: 0.72, green: 0.35, blue: 0.22)

    /// 浮动面板强制浅色 Aqua，避免跟系统深色变成一片灰黑。
    @MainActor
    static func applyLightAppearance(to window: NSWindow) {
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(red: 0.969, green: 0.945, blue: 0.910, alpha: 1)
    }
}

extension View {
    func wordPalPanelChrome() -> some View {
        self
            .foregroundStyle(WordPalTheme.ink)
            .background(WordPalTheme.paper)
    }

    func wordPalCard() -> some View {
        self
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(WordPalTheme.paperRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(WordPalTheme.paperLine.opacity(0.7), lineWidth: 1)
                    )
            )
    }
}

struct WordPalPrimaryButtonStyle: ButtonStyle {
    var enabled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(enabled ? Color.white : WordPalTheme.inkMuted)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(enabled
                          ? (configuration.isPressed ? WordPalTheme.forest.opacity(0.85) : WordPalTheme.forest)
                          : WordPalTheme.paperLine.opacity(0.5))
            )
    }
}

struct WordPalSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(WordPalTheme.forest)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(WordPalTheme.forest.opacity(configuration.isPressed ? 0.5 : 0.85), lineWidth: 1.2)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(configuration.isPressed ? WordPalTheme.forestSoft : Color.clear)
                    )
            )
    }
}

struct WordPalQuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(configuration.isPressed ? WordPalTheme.ink : WordPalTheme.inkMuted)
    }
}

struct WordPalWarnButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(WordPalTheme.danger)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(configuration.isPressed ? WordPalTheme.amberSoft.opacity(0.9) : WordPalTheme.amberSoft)
            )
    }
}

struct WordPalSectionHeader: View {
    let title: String
    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(WordPalTheme.forest)
                .frame(width: 3, height: 14)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WordPalTheme.ink)
            Spacer(minLength: 0)
        }
    }
}
