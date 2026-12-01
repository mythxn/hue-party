import AppKit
import HuePartyCore
import SwiftUI

@main
struct HuePartyApp: App {
    @State private var model: AppModel

    init() {
        Fonts.register()
        let model = AppModel()
        model.connect()
        _model = State(initialValue: model)
    }

    var body: some Scene {
        Window("Hue Party", id: "main") {
            ContentView().environment(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultSize(width: 420, height: 780)

        MenuBarExtra("Hue Party", systemImage: model.running ? "party.popper.fill" : "party.popper") {
            MenuContent().environment(model)
        }
    }
}

private struct MenuContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach(Mode.allCases) { mode in
            Button {
                model.mode = mode
                model.start()
            } label: {
                Label(mode.title, systemImage: model.running && model.mode == mode ? "checkmark" : mode.symbol)
            }
        }
        .disabled(model.connection != .connected)
        Divider()
        Button("Stop effect") { model.stop() }.disabled(!model.running)
        Button("All lights off") { model.allOff() }.disabled(model.connection != .connected)
        Divider()
        Button("Open Hue Party") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
