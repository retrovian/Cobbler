// Cobbler for iPhone — spine alignment measurements on an X-ray opened in the app.
// Companion to the macOS overlay in ../overlay; the maths (Model.swift) is a direct port.

import SwiftUI

@main
struct CobblerApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}
