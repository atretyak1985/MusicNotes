import SwiftUI

@main
struct TabNotebookApp: App {
    @State private var store = NotebookStore()

    var body: some Scene {
        WindowGroup {
            RootView().environment(store)
        }
    }
}
