import AppKit
import SwiftUI

@main
struct KazehayaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView()
                .environmentObject(viewModel)
                .onAppear {
                    appDelegate.viewModel = viewModel
                }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: menuBarIconName)
                if viewModel.connectionState == .connected,
                   let loss = viewModel.metrics.effectiveLossPercent ?? viewModel.metrics.rawLossPercent {
                    Text(String(format: "%.1f%%", loss))
                        .font(.caption2.monospacedDigit())
                }
            }
        }
        .menuBarExtraStyle(.window)

        Window("Kazehaya 控制台", id: "main-window") {
            MainWindowView()
                .environmentObject(viewModel)
                .frame(minWidth: 820, minHeight: 540)
                .onAppear {
                    appDelegate.viewModel = viewModel
                }
        }
        .defaultSize(width: 900, height: 600)
    }

    private var menuBarIconName: String {
        switch viewModel.connectionState {
        case .connected:
            return "wind.circle.fill"
        case .connecting, .disconnecting:
            return "arrow.triangle.2.circlepath.circle"
        case .error:
            return "exclamationmark.triangle.fill"
        case .disconnected:
            return "wind"
        }
    }
}
