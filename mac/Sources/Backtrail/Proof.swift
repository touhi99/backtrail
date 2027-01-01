import SwiftUI

struct StepLook {
    let name: String
    let color: Color
    let icon: String
    let help: String
}

let STEP_LOOK: [String: StepLook] = [
    "proven": StepLook(name: "Proven", color: .accent, icon: "checkmark.circle.fill", help: "Every check passed, one of them on the running app."),
    "confirmed": StepLook(name: "You confirmed", color: .accent, icon: "checkmark.circle", help: "You ticked it."),
    "quoted": StepLook(name: "On your words", color: .accent, icon: "quote.bubble", help: "An agent closed it on a line you wrote. The line is shown below the step."),
    "said": StepLook(name: "Said done", color: .mut, icon: "circle.dotted", help: "An agent or a session says it is finished. Nothing checked it."),
    "eyes": StepLook(name: "Needs your eyes", color: .open, icon: "eye", help: "Built. Only you can see or hear whether it works."),
    "doing": StepLook(name: "In progress", color: .moving, icon: "circle.lefthalf.filled", help: "You marked it in progress."),
    "open": StepLook(name: "To do", color: .ink, icon: "circle", help: "Not finished."),
    "suggested": StepLook(name: "Suggested", color: Color(hex: 0xa9a3ff), icon: "circle.dashed", help: "Taken from a session. Keep it or skip it."),
]

func stepLook(_ i: J) -> StepLook { STEP_LOOK[i["label"].str] ?? STEP_LOOK["open"]! }

func isFinished(_ i: J) -> Bool { ["proven", "confirmed", "quoted", "said"].contains(i["label"].str) }

private let CHECK_LOOK: [String: (String, Color)] = [
    "passed": ("checkmark", .accent), "failed": ("xmark", .dropped), "eyes": ("eye", .open),
    "unrun": ("minus", .mut), "unsaved": ("minus", .mut),
]

struct ProofView: View {
    let checks: [J]
    @State private var open = Snapshot.env["BACKTRAIL_PROOF"] != nil

    var body: some View {
        let failed = checks.contains { $0["state"].str == "failed" }
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
                    Text(failed ? "Check failed" : "\(checks.count) check\(checks.count == 1 ? "" : "s")")
                        .foregroundStyle(failed ? Color.dropped : Color.soft)
                }
                .font(.system(size: 12.5)).foregroundStyle(Color.mut).contentShape(Rectangle())
            }
            .buttonStyle(.fullArea)
            if open {
                ForEach(checks) { line($0) }
            }
        }
    }

    private func line(_ k: J) -> some View {
        let look = CHECK_LOOK[k["state"].str] ?? ("minus", .mut)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: look.0).font(.system(size: 10, weight: .bold)).foregroundStyle(look.1)
                .frame(width: 18, height: 18).background(look.1.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(k["claim"].str).font(.system(size: 13)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                Text(said(k)).font(.system(size: 12)).foregroundStyle(Color.mut).fixedSize(horizontal: false, vertical: true)
                    .help([k["command"].str, k["output"].str].filter { !$0.isEmpty }.joined(separator: "\n\n"))
                if k["pictured"].bool {
                    AsyncImage(url: URL(string: "\(API.base)/api/proof/picture?id=\(k["proof_id"].int)")) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                        .frame(maxWidth: 360, maxHeight: 220, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
    }

    private func said(_ k: J) -> String {
        let day = dayFmt(k["checked_at"].s)
        switch k["state"].str {
        case "eyes": return k["place"].str
        case "unrun": return "Not run yet"
        case "unsaved": return "Ran with unsaved changes, so it does not count"
        case "failed": return "Failed on \(day)"
        default:
            if k["owner"].bool { return "You: \(k["output"].str)" }
            let sha = k["kind"].str == "merge" ? " for \(k["sha"].str.prefix(7))" : ""
            return (k["failed_before"].bool ? "Failed before, passes now, " : "Never seen failing, passed ") + "\(day)\(sha)"
        }
    }
}
