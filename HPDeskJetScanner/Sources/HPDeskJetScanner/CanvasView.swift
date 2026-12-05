import AppKit
import SwiftUI

public struct CanvasView: View {
    @ObservedObject var state = AppState.shared

    public init() {}

    public var body: some View {
        ZStack {
            // Subtle adaptive canvas backdrop for Liquid Glass refraction
            canvasBackdrop
                .ignoresSafeArea()

            if let image = state.currentProcessedImage {
                GeometryReader { geo in
                    let canvasSize = geo.size
                    let imgSize = image.size
                    let fitted = aspectFit(imgSize: imgSize, in: canvasSize)

                    ZStack {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: fitted.width * state.zoomScale, height: fitted.height * state.zoomScale)
                            .offset(x: state.panOffset.width, y: state.panOffset.height)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .shadow(color: Color.black.opacity(0.22), radius: 18, x: 0, y: 8)

                        if state.displayMode == .overview && state.selectedTab == .crop {
                            CropOverlayView(
                                fittedSize: CGSize(width: fitted.width * state.zoomScale, height: fitted.height * state.zoomScale),
                                offset: state.panOffset,
                                cropRect: $state.cropRect
                            )
                        }
                    }
                    .frame(width: canvasSize.width, height: canvasSize.height)
                    .clipped()
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                if state.zoomScale > 1.0 {
                                    state.panOffset = CGSize(
                                        width: state.panOffset.width + value.translation.width * 0.1,
                                        height: state.panOffset.height + value.translation.height * 0.1
                                    )
                                }
                            }
                    )
                }
                .padding(.top, 56)
                .padding(.bottom, 86)
            } else {
                emptyStateView
                    .padding(.bottom, 60)
            }

            // Floating Liquid Glass Top Bar
            VStack {
                topGlassBar
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                Spacer()
            }

            // Floating Liquid Glass Canvas Toolbar (Bottom-Right above dock)
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    floatingToolbar
                        .padding(.trailing, 18)
                        .padding(.bottom, 96)
                }
            }

            // Scanning Progress Overlay
            if state.isScanning {
                scanningOverlay
            }
        }
    }

    private var canvasBackdrop: some View {
        ZStack {
            Color(nsColor: .underPageBackgroundColor)
            RadialGradient(
                colors: [
                    Color.accentColor.opacity(0.08),
                    Color.clear
                ],
                center: .center,
                startRadius: 40,
                endRadius: 520
            )
        }
    }

    private var topGlassBar: some View {
        LiquidGlassGroup(spacing: 12) {
            HStack {
                Picker("", selection: $state.displayMode) {
                    ForEach(DisplayMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)
                .padding(4)
                .liquidGlassCapsule()

                Spacer()

                if state.scannedPages.count > 1 {
                    HStack(spacing: 8) {
                        Button {
                            if state.selectedPageIndex > 0 {
                                state.selectedPageIndex -= 1
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .disabled(state.selectedPageIndex <= 0)

                        Text("Стр. \(state.selectedPageIndex + 1) из \(state.scannedPages.count)")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()

                        Button {
                            if state.selectedPageIndex < state.scannedPages.count - 1 {
                                state.selectedPageIndex += 1
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .disabled(state.selectedPageIndex >= state.scannedPages.count - 1)

                        Divider().frame(height: 14)

                        Button {
                            state.deleteCurrentPage()
                        } label: {
                            Image(systemName: "trash")
                                .foregroundColor(.red)
                        }
                        .help("Удалить текущую страницу")
                    }
                    .buttonStyle(.borderless)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .liquidGlassCapsule(interactive: true)
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color.clear)
                    .frame(width: 120, height: 120)
                    .liquidGlassCircle(tint: state.isDeviceConnected ? Color.accentColor.opacity(0.18) : nil)

                Image(systemName: "scanner")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 54, height: 54)
                    .foregroundStyle(state.isDeviceConnected ? Color.accentColor : Color.secondary)
            }

            VStack(spacing: 6) {
                Text(state.deviceDescriptor?.name ?? "HP Deskjet F2400 Series")
                    .font(.system(size: 18, weight: .semibold))

                HStack(spacing: 6) {
                    Circle()
                        .fill(state.isDeviceConnected ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(state.isDeviceConnected
                         ? "Сканер готов к работе • Планшет A4"
                         : "Подключите сканер по USB")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .liquidGlassCapsule()
            }

            Text("Нажмите «Просмотр» для быстрого превью или «Сканировать» для сохранения документа")
                .font(.system(size: 12.5))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .padding(32)
        .liquidGlassCard(cornerRadius: 28)
    }

    private var scanningOverlay: some View {
        ZStack {
            Color.black.opacity(0.25)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                ProgressView()
                    .scaleEffect(1.25)
                    .progressViewStyle(.circular)

                Text(state.scanStatusMessage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.primary)

                if state.scanProgressBytes > 0 {
                    Text("\(state.scanProgressBytes / 1024) КБ получено")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                Button("Отмена") {
                    state.cancelScan()
                }
                .liquidGlassButton(prominent: true)
                .tint(.red)
                .disabled(state.isCancelling)
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 26)
            .liquidGlassCard(cornerRadius: 24)
            .shadow(color: Color.black.opacity(0.18), radius: 24, x: 0, y: 10)
        }
    }

    private var floatingToolbar: some View {
        LiquidGlassGroup(spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    state.rotateCCW()
                } label: {
                    Image(systemName: "rotate.left")
                }
                .help("Повернуть против часовой стрелки (90°)")

                Button {
                    state.rotateCW()
                } label: {
                    Image(systemName: "rotate.right")
                }
                .help("Повернуть по часовой стрелке (90°)")

                Divider().frame(height: 16)

                Button {
                    state.zoomOut()
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .help("Уменьшить")

                Button {
                    state.zoomIn()
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .help("Увеличить")

                Button {
                    state.zoomFitToWindow()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .help("По размеру окна")

                Divider().frame(height: 16)

                Button {
                    state.saveDocument()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .help("Сохранить файл...")
            }
            .buttonStyle(.borderless)
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .liquidGlassCapsule(interactive: true)
        }
    }

    private func aspectFit(imgSize: CGSize, in container: CGSize) -> CGSize {
        guard imgSize.width > 0, imgSize.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let pad: CGFloat = 20.0
        let availW = max(1, container.width - pad * 2)
        let availH = max(1, container.height - pad * 2)
        let scale = min(availW / imgSize.width, availH / imgSize.height)
        return CGSize(width: imgSize.width * scale, height: imgSize.height * scale)
    }
}

// MARK: - Crop Overlay View
struct CropOverlayView: View {
    let fittedSize: CGSize
    let offset: CGSize
    @Binding var cropRect: CGRect // normalized 0...1

    var body: some View {
        let overlayW = fittedSize.width
        let overlayH = fittedSize.height

        let rectX = cropRect.origin.x * overlayW - overlayW / 2
        let rectY = cropRect.origin.y * overlayH - overlayH / 2
        let rectW = cropRect.size.width * overlayW
        let rectH = cropRect.size.height * overlayH

        ZStack {
            Rectangle()
                .stroke(Color.yellow, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .frame(width: rectW, height: rectH)
                .background(Color.yellow.opacity(0.08))
                .offset(x: rectX + rectW / 2 + offset.width, y: rectY + rectH / 2 + offset.height)
                .gesture(
                    DragGesture()
                        .onChanged { val in
                            let dx = val.translation.width / overlayW
                            let dy = val.translation.height / overlayH
                            let newX = min(max(0, cropRect.origin.x + dx * 0.05), 1.0 - cropRect.width)
                            let newY = min(max(0, cropRect.origin.y + dy * 0.05), 1.0 - cropRect.height)
                            cropRect.origin = CGPoint(x: newX, y: newY)
                        }
                )
        }
        .frame(width: overlayW, height: overlayH)
    }
}
