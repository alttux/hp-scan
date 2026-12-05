import AppKit
import SwiftUI

public struct CanvasView: View {
    @ObservedObject var state = AppState.shared
    
    @State private var dragStartRect: CGRect? = nil
    
    public init() {}
    
    public var body: some View {
        VStack(spacing: 0) {
            // Top Bar
            topBar
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // Canvas Body
            ZStack {
                // Background
                Color(nsColor: .controlBackgroundColor)
                    .edgesIgnoringSafeArea(.all)
                
                if let image = state.currentProcessedImage {
                    // Document Preview with Crop Overlay
                    GeometryReader { geo in
                        let canvasSize = geo.size
                        let imgSize = image.size
                        let fitted = aspectFit(imgSize: imgSize, in: canvasSize)
                        
                        ZStack {
                            // The Document Image
                            Image(nsImage: image)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: fitted.width * state.zoomScale, height: fitted.height * state.zoomScale)
                                .offset(x: state.panOffset.width, y: state.panOffset.height)
                                .shadow(color: Color.black.opacity(0.2), radius: 8, x: 0, y: 4)
                            
                            // Crop Overlay (only in Overview mode when crop tab is active or crop is custom)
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
                } else {
                    // Empty State Placeholder (matching VueScan)
                    emptyStateView
                }
                
                // Scanning Progress Overlay
                if state.isScanning {
                    scanningOverlay
                }
                
                // Floating Toolbar at Bottom-Right
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        floatingToolbar
                            .padding(14)
                    }
                }
            }
        }
    }
    
    private var topBar: some View {
        HStack {
            Picker("", selection: $state.displayMode) {
                ForEach(DisplayMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 260)
            
            Spacer()
            
            // Multi-page switcher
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
                        .font(.system(size: 12, weight: .medium))
                    
                    Button {
                        if state.selectedPageIndex < state.scannedPages.count - 1 {
                            state.selectedPageIndex += 1
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(state.selectedPageIndex >= state.scannedPages.count - 1)
                    
                    Button {
                        state.deleteCurrentPage()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("Удалить текущую страницу")
                }
            }
        }
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.08))
                    .frame(width: 130, height: 130)
                
                Image(systemName: "scanner")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .foregroundColor(.accentColor.opacity(0.8))
            }
            
            VStack(spacing: 6) {
                Text(state.deviceDescriptor?.name ?? "HP Deskjet F2400 Series")
                    .font(.system(size: 16, weight: .semibold))
                
                Text(state.isDeviceConnected
                     ? "Сканер готов к работе • Планшет A4"
                     : "Подключите сканер по USB")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
            
            Text("Нажмите «Просмотр» для быстрого превью или «Сканировать» для сканирования документа")
                .font(.system(size: 12))
                .foregroundColor(.secondary.opacity(0.8))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
                .padding(.top, 4)
        }
    }
    
    private var scanningOverlay: some View {
        ZStack {
            Color.black.opacity(0.3)
                .edgesIgnoringSafeArea(.all)
            
            VStack(spacing: 14) {
                ProgressView()
                    .scaleEffect(1.2)
                    .progressViewStyle(.circular)
                
                Text(state.scanStatusMessage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.primary)
                
                if state.scanProgressBytes > 0 {
                    Text("\(state.scanProgressBytes / 1024) КБ получено")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                
                Button("Отмена") {
                    state.cancelScan()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(state.isCancelling)
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .shadow(radius: 12)
            )
        }
    }
    
    private var floatingToolbar: some View {
        HStack(spacing: 4) {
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
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.92))
                .shadow(color: Color.black.opacity(0.15), radius: 6, x: 0, y: 2)
        )
        .buttonStyle(.borderless)
    }
    
    private func aspectFit(imgSize: CGSize, in container: CGSize) -> CGSize {
        guard imgSize.width > 0, imgSize.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let pad: CGFloat = 24.0
        let availW = container.width - pad * 2
        let availH = container.height - pad * 2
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
            // Crop Box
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
