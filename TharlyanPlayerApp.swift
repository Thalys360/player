import SwiftUI

@main
struct TharlyanPlayerApp: App {
    @StateObject private var library = Library()
    @StateObject private var engine = PlayerEngine()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(library)
                .environmentObject(engine)
                .preferredColorScheme(.dark)
        }
    }
}
