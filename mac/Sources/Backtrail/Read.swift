import SwiftUI

private let WORDS = ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]

private func openPage(_ p: J) {
    if let url = URL(string: p["url"].str) { NSWorkspace.shared.open(url) }
}

private struct Cover: View {
    let p: J

    var body: some View {
        if p["picture"].bool {
            AsyncImage(url: API.url("/api/reading/cover?id=\(p["id"].int)")) { $0.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.04) }
        }
    }
}

struct ReadView: View {
    @EnvironmentObject var store: Store
    @State private var pages: [J]? = API.cached("/api/reading")?.arr

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let pages {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(pages.count < WORDS.count ? WORDS[pages.count] : "\(pages.count)") page\(pages.count == 1 ? "" : "s") worth reading")
                            .font(.system(size: 36, weight: .bold)).tracking(-1)
                        Text("Only pages that are kept up to date. When a project changes, its page is checked again. Older drafts are in Memory.")
                            .font(.system(size: 15)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .top), count: 3), spacing: 20) {
                        ForEach(pages) { p in book(p) }
                    }
                }
            }
            .padding(.horizontal, 32).padding(.top, 34).padding(.bottom, 44)
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task(id: store.tick) { if let j = try? await API.get("/api/reading") { pages = j.arr } }
    }

    private func book(_ p: J) -> some View {
        Button { openPage(p) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.aspectRatio(320.0 / 170.0, contentMode: .fit).overlay { Cover(p: p) }.clipped()
                VStack(alignment: .leading, spacing: 5) {
                    Text(p["title"].str).font(.system(size: 16.5, weight: .semibold))
                    Text(p["about"].str).font(.system(size: 13.5)).foregroundStyle(Color.soft).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 17).padding(.vertical, 15).frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
            .panel()
        }
        .buttonStyle(.fullArea).help("Opens in the browser")
    }
}

struct ReadingRow: View {
    let pages: [J]

    var body: some View {
        HStack(spacing: 12) {
            Text("To read").font(.system(size: 13.5)).foregroundStyle(Color.mut)
            ForEach(pages) { p in
                Button { openPage(p) } label: {
                    HStack(spacing: 11) {
                        Cover(p: p).frame(width: 74, height: 42).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text(p["title"].str).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                    }
                    .padding(.leading, 8).padding(.trailing, 18).padding(.vertical, 8).contentShape(Rectangle()).panel()
                }
                .buttonStyle(.fullArea).help(p["about"].str)
            }
        }
    }
}
