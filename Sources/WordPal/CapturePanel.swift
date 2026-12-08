import AppKit
import SwiftUI
import WordKit

@MainActor
final class CapturePanelController {
    static let shared = CapturePanelController()
    private var panel: NSPanel?
    let viewModel = CaptureViewModel()

    func show() {
        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 120),
                styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
                backing: .buffered, defer: false
            )
            p.title = "存入生词"
            p.level = .floating
            p.isFloatingPanel = true
            p.hidesOnDeactivate = false
            p.contentView = NSHostingView(rootView: CaptureView(viewModel: viewModel))
            panel = p
        }
        viewModel.prepare()
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            let size = panel!.frame.size
            panel!.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 120))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
    }
}

struct CaptureView: View {
    @ObservedObject var viewModel: CaptureViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("输入单词，或粘贴整句英文…", text: $viewModel.input)
                .textFieldStyle(.roundedBorder)
                .onSubmit { viewModel.submit() }
            switch viewModel.phase {
            case .idle:
                Text("回车查询 · Esc 取消")
                    .font(.caption).foregroundStyle(.secondary)
            case .loading:
                HStack { ProgressView().controlSize(.small); Text("LLM 解析中…").font(.caption) }
            case .error(let message):
                Text(message).font(.caption).foregroundStyle(.red)
            case .candidates:
                CandidateListView(viewModel: viewModel)
            }
        }
        .padding(14)
        .frame(width: 520)
        .onExitCommand { CapturePanelController.shared.close() }
    }
}

struct CandidateListView: View {
    @ObservedObject var viewModel: CaptureViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(viewModel.candidates) { c in
                Toggle(isOn: Binding(
                    get: { viewModel.selected.contains(c.term) },
                    set: { on in
                        if on { viewModel.selected.insert(c.term) } else { viewModel.selected.remove(c.term) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(c.term).bold()
                            Text(c.phonetic).font(.caption).foregroundStyle(.secondary)
                            if viewModel.duplicates.contains(c.term) {
                                Text("已在生词本").font(.caption).foregroundStyle(.orange)
                            }
                        }
                        Text("\(c.pos) \(c.contextMeaning)").font(.callout)
                    }
                }
            }
            HStack {
                Button("存入选中（⏎）") { viewModel.confirm() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(viewModel.selected.isEmpty)
                Button("取消") { CapturePanelController.shared.close() }
            }
        }
    }
}
