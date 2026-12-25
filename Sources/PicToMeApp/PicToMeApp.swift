import SwiftUI

@main
struct PicToMeApp: App {
    var body: some Scene {
        Window(AppIdentity.name, id: "main") {
            ContentView()
        }
        .defaultSize(width: 960, height: 680)
    }
}
