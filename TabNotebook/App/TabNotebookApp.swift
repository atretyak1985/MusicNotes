import SwiftUI

@main
struct TabNotebookApp: App {
    @State private var store = NotebookStore()

    init() { Theme.install() }

    var body: some Scene {
        WindowGroup {
            RootView().environment(store).tint(.rust)
        }
    }
}
