import AppKit
import SwiftUI

public struct ContentView: View {
    @ObservedObject var state = AppState.shared
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    public init() {}

    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarTabsView()
                .navigationSplitViewColumnWidth(min: 310, ideal: 345, max: 420)
        } detail: {
            ZStack(alignment: .bottom) {
                CanvasView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                BottomBarView()
            }
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 940, idealWidth: 1100, minHeight: 660, idealHeight: 760)
        .alert(isPresented: $state.showErrorAlert) {
            Alert(
                title: Text("Ошибка сканирования"),
                message: Text(state.lastErrorMessage ?? "Неизвестная ошибка"),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}
