import AppKit
import SwiftUI

public struct BottomBarView: View {
    @ObservedObject var state = AppState.shared

    public init() {}

    public var body: some View {
        VStack(spacing: 8) {
            if state.showSuccessToast {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text(state.successToastText)
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .liquidGlassCapsule(tint: Color.green.opacity(0.22))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            LiquidGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        state.startScan(isPreview: true)
                    } label: {
                        Label("Просмотр", systemImage: "eye")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .liquidGlassButton()
                    .disabled(state.isScanning || !state.isDeviceConnected)

                    Button {
                        state.startScan(isPreview: false)
                    } label: {
                        Label("Сканировать", systemImage: "scanner.fill")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .liquidGlassButton(prominent: true)
                    .tint(Color(red: 0.96, green: 0.68, blue: 0.05))
                    .disabled(state.isScanning || !state.isDeviceConnected)

                    Button {
                        state.saveDocument()
                    } label: {
                        Label("Сохранить", systemImage: "square.and.arrow.down")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .liquidGlassButton()
                    .disabled(state.scannedPages.isEmpty)

                    Button {
                        state.startScan(isPreview: false)
                    } label: {
                        Label("Сканировать+", systemImage: "doc.badge.plus")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .liquidGlassButton()
                    .disabled(state.isScanning || !state.isDeviceConnected || state.scannedPages.isEmpty)
                    .help("Отсканировать следующую страницу и добавить в документ")

                    Button {
                        state.clearAllPages()
                    } label: {
                        Text("Сброс")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .liquidGlassButton()
                    .disabled(state.scannedPages.isEmpty)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .liquidGlassCapsule()
            }

            // Compact translucent status footer
            HStack(spacing: 16) {
                Text(state.isScanning
                     ? state.scanStatusMessage
                     : (state.isDeviceConnected
                        ? "HP Deskjet F2400 готов к работе"
                        : "Сканер не подключен"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                Spacer()

                Text(state.currentMetricsText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 6)
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: state.showSuccessToast)
    }
}
