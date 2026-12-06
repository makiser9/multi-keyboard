import SwiftUI

@main
struct ClickTypeApp: App {
    @StateObject private var engine = ClickTypeEngineBridge()

    var body: some Scene {
        WindowGroup {
            ContentView(engine: engine)
                .onAppear {
                    let prefs = ClickTypePreferences.shared
                    engine.mountDictionary(
                        pkdictPath: prefs.bundledPKDictPath(),
                        walPath: prefs.userWalFileURL(hasFullAccess: true).path
                    )
                }
        }
    }
}
