import MicMuteCore
import SwiftUI

@main
struct MicMuteApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
  @StateObject private var model: AppModel

  init() {
    let appModel = AppModel()
    _model = StateObject(wrappedValue: appModel)
    Task { @MainActor in appModel.start() }
  }

  var body: some Scene {
    MenuBarExtra {
      MenuBarView(model: model, permission: model.permission)
    } label: {
      Image(systemName: model.menuDisplayState.systemImage)
        .symbolRenderingMode(.hierarchical)
        .accessibilityLabel(model.menuDisplayState.accessibilityDescription)
        .onAppear { appDelegate.model = model }
    }
    .menuBarExtraStyle(.menu)
    .commands {
      CommandGroup(replacing: .appSettings) {
        Button("Settings…") { model.presentSettings() }
          .keyboardShortcut(",", modifiers: .command)
      }
    }
  }
}
