import AppKit
import Foundation

public final class AppDelegate: NSObject, NSApplicationDelegate {
    public weak var viewModel: AppViewModel?

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let vm = viewModel, vm.connectionState.isActive else {
            viewModel?.systemProxyManager.restoreSystemProxyIfNeeded()
            return .terminateNow
        }

        Task { @MainActor in
            await vm.disconnect()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
