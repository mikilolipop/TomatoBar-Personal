import Combine
import SwiftUI

/// A silent, persistent reminder independent of macOS notification permissions.
final class TBReminder {
    private var panel: NSPanel?
    private var stateCancellable: AnyCancellable?

    var isVisible: Bool { panel?.isVisible == true }

    static func isSkipRestDisabled(storageError: String?) -> Bool { storageError != nil }
    static func isContinueActionDisabled(storageError: String?) -> Bool { storageError != nil }

    func show(timer: TBTimer) {
        guard timer.state.needsAttention else { return }
        if panel == nil {
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 310),
                                 styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "番茄钟 · 时间到了"
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            panel = window
        }
        panel?.level = (UserDefaults.standard.object(forKey: "raiseReminder") as? Bool ?? true) ? .floating : .normal
        let content = NSHostingView(rootView: ReminderView(timer: timer) { [weak self] in self?.dismiss() })
        panel?.contentView = content
        content.layoutSubtreeIfNeeded()
        panel?.setContentSize(content.fittingSize)
        panel?.center()
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
        panel?.orderFrontRegardless()

        stateCancellable = Publishers.CombineLatest(timer.$state, timer.$storageError)
            .receive(on: RunLoop.main)
            .sink { [weak self, weak timer] state, storageError in
                guard let self = self, let timer = timer else { return }
                if !state.needsAttention && !timer.state.needsAttention &&
                    storageError == nil && timer.storageError == nil {
                    self.dismiss()
                } else {
                    self.resizeToFitContent()
                }
            }
    }

    private func resizeToFitContent() {
        guard let panel = panel, panel.isVisible, let contentView = panel.contentView else { return }
        contentView.layoutSubtreeIfNeeded()
        let targetSize = contentView.fittingSize
        guard targetSize.width > 0, targetSize.height > 0 else { return }
        let previousFrame = panel.frame
        panel.setContentSize(targetSize)
        var updatedFrame = panel.frame
        updatedFrame.origin.x = previousFrame.midX - updatedFrame.width / 2
        updatedFrame.origin.y = previousFrame.maxY - updatedFrame.height
        if let visible = (panel.screen ?? NSScreen.main)?.visibleFrame {
            updatedFrame.origin.x = min(max(updatedFrame.origin.x, visible.minX),
                                        max(visible.minX, visible.maxX - updatedFrame.width))
            updatedFrame.origin.y = min(max(updatedFrame.origin.y, visible.minY),
                                        max(visible.minY, visible.maxY - updatedFrame.height))
        }
        panel.setFrameOrigin(updatedFrame.origin)
    }

    func dismiss() {
        stateCancellable?.cancel()
        stateCancellable = nil
        panel?.orderOut(nil)
    }

    func refreshAppearance() {
        panel?.invalidateShadow()
        panel?.contentView?.needsDisplay = true
    }
}

private struct ReminderView: View {
    @ObservedObject var timer: TBTimer
    let dismiss: () -> Void
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: timer.state.phase == .workFinished ? "checkmark.circle.fill" : "sun.max.fill")
                .font(.system(size: 44)).foregroundColor(Garden.red).accessibilityHidden(true)
            Text(timer.phaseLabel).font(.system(size: 26, weight: .semibold))
            Text(timer.state.phase == .workFinished
                 ? "「\(timer.state.name)」已完成。\n站起来活动一下，让眼睛休息一会儿。"
                 : "休息结束了。\n准备好后，再开始下一轮专注。")
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("结束本组") {
                    timer.stop()
                    // stop() persists the newly idle state through change(). If that write
                    // failed the completed record is still memory-only, so keep the panel
                    // open with its red warning instead of dismissing into a bare menu-bar
                    // dot (P27). Clicking again after the disk recovers dismisses normally.
                    if timer.storageError == nil { dismiss() }
                }
                if timer.state.phase == .workFinished {
                    Button("跳过休息") {
                        timer.skipRest()
                        if timer.storageError == nil { dismiss() }
                    }
                    .disabled(TBReminder.isSkipRestDisabled(storageError: timer.storageError))
                }
                Button(timer.state.phase == .workFinished ? "开始休息 · \(timer.restMinutes) 分钟" : "开始下一轮") {
                    if timer.state.phase == .workFinished { timer.startRest() } else { timer.startWork() }
                    if !timer.state.needsAttention { dismiss() }
                }.buttonStyle(.borderedProminent)
                    .disabled(TBReminder.isContinueActionDisabled(storageError: timer.storageError))
            }
            if let error = timer.storageError {
                HStack(spacing: 10) {
                    Text(error).font(.caption).foregroundColor(Garden.red)
                    Button(timer.storageRetryTitle) { timer.retryStorage() }.font(.caption)
                }
            }
        }.padding(30).frame(width: 420)
            .background(Garden.paper).foregroundColor(Garden.ink).accentColor(Garden.redFill)
    }
}
