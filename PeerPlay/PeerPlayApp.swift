import PeerKit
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
            if arguments.contains("-noRelay") { app.useRelay(nil) }
            if arguments.contains("-deadRelay") { app.useRelay(RelayAddress("ws://127.0.0.1:1")) }
          }
        #endif
    }
  }
}
