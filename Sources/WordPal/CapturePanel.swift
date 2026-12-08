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
            // 携带修复 1：orderOut/close 后不释放，避免 ARC 过度释放悬垂指针
            p.isReleasedWhenClosed = false
            // 真机验收发现：默认 collectionBehavior 下面板会被留在原 Space，
            // 切到其他应用/空间后"消失"且热键再呼出也不可见；跨 Space 跟随修复
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentView = NSHostingView(rootView: CaptureView(viewModel: viewModel))
            // 携带修复 5：candidates 态内容增高触发 resize 时重算位置，保持屏幕中上方
            NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification, object: p, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let p = self.panel else { return }
                    self.reposition(p)
                }
            }
            panel = p
        }
        viewModel.prepare()
        if let p = panel { reposition(p) }
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
        // 携带修复 4：显式聚焦输入框；首次展示 SwiftUI 可能尚未装配 NSTextField，下一轮再试
        focusInputField()
        Task { [weak self] in self?.focusInputField() }
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func reposition(_ p: NSPanel) {
        guard let screen = p.screen ?? NSScreen.main else { return }
        let f = screen.visibleFrame
        let size = p.frame.size
        p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 120))
    }

    private func focusInputField() {
        guard let p = panel, let content = p.contentView else { return }
        p.layoutIfNeeded()
        if let field = Self.findEditableTextField(in: content) {
            p.makeFirstResponder(field)
        }
    }

    private static func findEditableTextField(in view: NSView) -> NSTextField? {
        if let tf = view as? NSTextField, tf.isEditable { return tf }
        for sub in view.subviews {
            if let tf = findEditableTextField(in: sub) { return tf }
        }
        return nil
    }
}

struct CaptureView: View {
    @ObservedObject var viewModel: CaptureViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("输入单词，或粘贴整句英文…", text: $viewModel.input)
                .textFieldStyle(.roundedBorder)
                // 携带修复 2：回车按 phase 分派，candidates 态兑现"存入选中（⏎）"承诺
                .onSubmit {
                    switch viewModel.phase {
                    case .candidates:
                        if !viewModel.selected.isEmpty { viewModel.confirm() }
                    case .loading:
                        break
                    default:
                        viewModel.submit()
                    }
                }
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
