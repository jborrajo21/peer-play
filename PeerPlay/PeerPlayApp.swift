import SwiftUI

@main
struct PeerPlayApp: App {
  @State private var app = AppModel()

  var body: some Scene {
    WindowGroup {
      RootView(app: app)
        #if DEBUG
          .task {
            if ProcessInfo.processInfo.arguments.contains("-loopback") { app.startLoopback() }
          }
        #endif
    }
  }
}
