import SwiftUI

struct ChangeLine: View {
    let x: J

    var body: some View {
        let url = URL(string: x["url"].str)
        Button { if let url { NSWorkspace.shared.open(url) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(dayFmt(x["day"].str)).font(.system(size: 12.5)).foregroundStyle(Color.mut).frame(width: 52, alignment: .leading)
                Text(x["line"].str).font(.system(size: 14.5)).foregroundStyle(Color.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.fullArea).disabled(x["url"].str.isEmpty)
    }
}

struct FinishedView: View {
    let thread: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Every finished change").font(.system(size: 15, weight: .semibold))
                Text("newest first, back to the start").font(.system(size: 12.5)).foregroundStyle(Color.mut)
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 10)
            PagedRows(thread, "changes", size: 40) { x in ChangeLine(x: x).padding(.horizontal, 20).padding(.vertical, 9) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(radius: 18)
    }
}
