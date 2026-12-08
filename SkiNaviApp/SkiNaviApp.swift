import SwiftUI

@main
struct SkiNaviApp: App {
    @State private var model = AppModel()
    @State private var navigation = NavigationController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .environment(navigation)
        }
    }
}
