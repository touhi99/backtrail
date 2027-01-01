import SwiftUI

struct GuideAsk: Identifiable {
    let id: String
    let label: String
    var active = false
    let action: () -> Void
}

struct AsksRow: View {
    let asks: [GuideAsk]
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(asks) { a in AskButton(ask: a) }
        }
    }
}

struct AskButton: View {
    let ask: GuideAsk
    @State private var hover = false
    var body: some View {
        Button(action: ask.action) {
            HStack(spacing: 8) {
                Text(ask.label).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).opacity(0.7)
            }
            .padding(.horizontal, 15).frame(height: 38)
            .foregroundStyle(ask.active ? Color.white : Color.ink)
            .background {
                if ask.active {
                    Capsule().fill(LinearGradient(colors: [Color(hex: 0xa294ff), BRAND], startPoint: .top, endPoint: .bottom))
                        .shadow(color: BRAND.opacity(0.6), radius: 10, y: 4)
                } else {
                    Capsule().fill(Color.white.opacity(hover ? 0.08 : 0.04))
                }
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(ask.active ? 0.18 : hover ? 0.2 : 0.12), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.fullArea)
        .onHover { hover = $0 }
        .accessibilityAddTraits(ask.active ? .isSelected : [])
    }
}

struct GuideHeader: View {
    let head: String
    var sub: String? = nil
    var compact = false
    let asks: [GuideAsk]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(head).font(.system(size: compact ? 19 : 24, weight: .bold)).tracking(-0.5).fixedSize(horizontal: false, vertical: true)
            if let sub { Text(sub).font(.system(size: 13.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) }
            AsksRow(asks: asks)
        }
    }
}
