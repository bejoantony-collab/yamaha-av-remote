import SwiftUI
import UIKit

enum Theme {
    static let background = LinearGradient(
        colors: [Color(red: 0.07, green: 0.07, blue: 0.09), Color(red: 0.11, green: 0.10, blue: 0.13)],
        startPoint: .top, endPoint: .bottom)
    static let card = Color.white.opacity(0.06)
    static let cardStroke = Color.white.opacity(0.08)
    static let accent = Color(red: 1.0, green: 0.62, blue: 0.24)      // warm amber
    static let accentSoft = Color(red: 1.0, green: 0.62, blue: 0.24).opacity(0.18)
    static let secondary = Color.white.opacity(0.55)
}

struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.cardStroke))
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardModifier(padding: padding)) }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(1.2)
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A round icon button used across the remote.
struct RoundButton: View {
    let systemName: String
    var size: CGFloat = 56
    var active = false
    var label: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: systemName)
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .frame(width: size, height: size)
                    .background(active ? Theme.accent : Theme.card, in: Circle())
                    .foregroundStyle(active ? Color.black : Color.white)
                    .overlay(Circle().stroke(Theme.cardStroke))
                if let label {
                    Text(label).font(.caption2).foregroundStyle(Theme.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// Selectable pill used for inputs and sound programs.
struct Chip: View {
    let title: String
    var icon: String? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(selected ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(selected ? Color.black : Color.white)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.cardStroke))
        }
        .buttonStyle(.plain)
    }
}

/// Formats seconds as m:ss.
func timeString(_ seconds: Int) -> String {
    guard seconds > 0 else { return "0:00" }
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
}
