import AppKit
import SwiftUI

public struct BottomBarView: View {
    @ObservedObject var state = AppState.shared
    
    public init() {}
    
    public var body: some View {
        VStack(spacing: 0) {
            Divider()
            
            // Buttons Row
            HStack(spacing: 12) {
                // Button 1: Preview
                Button {
                    state.startScan(isPreview: true)
                } label: {
                    Text("Просмотр")
                        .font(.system(size: 13, weight: .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .disabled(state.isScanning || !state.isDeviceConnected)
                
                // Button 2: Scan (Primary Highlighted Amber/Yellow like VueScan)
                Button {
                    state.startScan(isPreview: false)
                } label: {
                    Text("Сканировать")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                }
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(state.isScanning || !state.isDeviceConnected ? Color.gray.opacity(0.3) : Color(red: 0.98, green: 0.73, blue: 0.02))
                )
                .buttonStyle(.plain)
                .disabled(state.isScanning || !state.isDeviceConnected)
                
                // Button 3: Save
                Button {
                    state.saveDocument()
                } label: {
                    Text("Сохранить")
                        .font(.system(size: 13, weight: .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .disabled(state.scannedPages.isEmpty)
                
                // Button 4: Scan+ (Append page to multi-page document)
                Button {
                    state.startScan(isPreview: false)
                } label: {
                    Text("Сканировать+")
                        .font(.system(size: 13, weight: .regular))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .disabled(state.isScanning || !state.isDeviceConnected || state.scannedPages.isEmpty)
                .help("Отсканировать следующую страницу и добавить в документ")
                
                // Button 5: Clear
                Button {
                    state.clearAllPages()
                } label: {
                    Text("Сброс")
                        .font(.system(size: 13, weight: .regular))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .disabled(state.scannedPages.isEmpty)
                
                Spacer()
                
                if state.showSuccessToast {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text(state.successToastText)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.green.opacity(0.12))
                    .cornerRadius(6)
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // Status bar footer (matching VueScan layout)
            HStack {
                Text(state.isScanning
                     ? state.scanStatusMessage
                     : "Нажмите «Просмотр», настройте рамку, нажмите «Сканировать»")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                
                Spacer()
                
                Text(state.isDeviceConnected
                     ? "Источник: HP Deskjet F2400, Непрозрачный носитель"
                     : "Сканер не подключен")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                
                Spacer()
                
                Text(state.currentMetricsText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(Color(nsColor: .controlBackgroundColor))
        }
    }
}
