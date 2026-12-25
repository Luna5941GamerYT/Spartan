import SwiftUI

@main
struct SpartanApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                FileBrowserView()
                    .tabItem {
                        Label("Files", systemImage: "folder")
                    }

                DaemonMonitorView()
                    .tabItem {
                        Label("Daemons", systemImage: "cpu")
                    }

                SSHClientView()
                    .tabItem {
                        Label("SSH", systemImage: "terminal")
                    }
            }
        }
    }
}
