import AppKit
import SwiftUI

public struct ContentView: View {
    @ObservedObject var state = AppState.shared
    
    public init() {}
    
    public var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                SidebarTabsView()
                    .frame(minWidth: 320, idealWidth: 360, maxWidth: 450)
                
                CanvasView()
                    .frame(minWidth: 480)
            }
            
            BottomBarView()
        }
        .frame(minWidth: 900, idealWidth: 1050, minHeight: 640, idealHeight: 740)
        .alert(isPresented: $state.showErrorAlert) {
            Alert(
                title: Text("Ошибка сканирования"),
                message: Text(state.lastErrorMessage ?? "Неизвестная ошибка"),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}
