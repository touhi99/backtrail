import SwiftUI

enum MemoryTab: String, CaseIterable {
    case search = "Search"
    case lanes = "Decisions over time"
    case tracks = "Day by day"
    case corrections = "Corrections"
}

struct MemoryView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        switch store.memory {
        case .search:
            VStack(alignment: .leading, spacing: 0) {
                MemoryHeader().padding(.horizontal, 32).padding(.top, 28).frame(maxWidth: 1080, alignment: .leading).frame(maxWidth: .infinity)
                SearchView(initial: "")
            }
        case .lanes: LanesView()
        case .tracks: TracksView()
        case .corrections: CorrectionsView()
        }
    }
}

struct MemoryHeader: View {
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(spacing: 16) {
            Text("Memory").font(.system(size: 22, weight: .semibold)).tracking(-0.3)
            HStack(spacing: 2) {
                ForEach(MemoryTab.allCases, id: \.self) { tab in
                    let on = store.memory == tab
                    Button { store.memory = tab } label: {
                        Text(tab.rawValue).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 11).frame(height: 26)
                            .background(on ? Color.white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(on ? Color.white.opacity(0.05) : .clear, lineWidth: 1))
                            .foregroundStyle(on ? Color.ink : Color.mut)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.fullArea)
                }
            }
            .padding(2)
            .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
        }
    }
}
