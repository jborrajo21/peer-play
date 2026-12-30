import SwiftUI

@main
struct PeerPlayApp: App {
  @State private var app = AppModel()

  var body: some Scene {
    WindowGroup {
      RootView(app: app)
        #if DEBUG
          .task {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-loopback") { app.startLoopback() }
            if arguments.contains("-localRelay") { await app.startLocalRelay() }
          }
        #endif
    }
  }
}
