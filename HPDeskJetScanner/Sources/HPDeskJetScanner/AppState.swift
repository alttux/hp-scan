import AppKit
import Combine
import Foundation
import SwiftUI

public enum SidebarTab: String, CaseIterable, Identifiable {
    case input = "На входе"
    case crop = "Кадрирование"
    case filter = "Фильтр"
    case color = "Цвет"
    case output = "На выходе"
    case settings = "Настройки"

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .input: return "Вход"
        case .crop: return "Обрезка"
        case .filter: return "Фильтр"
        case .color: return "Цвет"
        case .output: return "Выход"
        case .settings: return "Инфо"
        }
    }

    public var symbolName: String {
        switch self {
        case .input: return "scanner"
        case .crop: return "crop"
        case .filter: return "camera.filters"
        case .color: return "paintpalette"
        case .output: return "square.and.arrow.down"
        case .settings: return "info.circle"
        }
    }
}

public enum PaperSize: String, CaseIterable, Identifiable {
    case a4 = "A4 (210 × 297 мм)"
    case letter = "Letter (216 × 279 мм)"
    case photo10x15 = "Фото 10 × 15 см"
    case maxFlatbed = "Максимум (216 × 297 мм)"
    case custom = "Пользовательский"
    
    public var id: String { rawValue }
    
    public func extents(for dpi: Int) -> (x: Int, y: Int) {
        let baseDpi = 300.0
        let scale = Double(dpi) / baseDpi
        switch self {
        case .a4:
            return (Int(2480 * scale), Int(3507 * scale))
        case .letter:
            return (Int(2550 * scale), Int(3300 * scale))
        case .photo10x15:
            return (Int(1181 * scale), Int(1772 * scale))
        case .maxFlatbed, .custom:
            return (Int(2550 * scale), Int(3507 * scale))
        }
    }
}

public enum DisplayMode: String, CaseIterable, Identifiable {
    case overview = "Обзор"
    case croppedArea = "Обрезанная область"
    
    public var id: String { rawValue }
}

public struct ScannedPage: Identifiable {
    public let id = UUID()
    public let rawJPEG: Data
    public let originalImage: NSImage
    public let dpi: Int
    public let timestamp: Date
}

@MainActor
public class AppState: ObservableObject {
    public static let shared = AppState()
    
    // Navigation
    @Published public var selectedTab: SidebarTab = .input
    @Published public var displayMode: DisplayMode = .overview
    
    // Device info
    @Published public var isDeviceConnected: Bool = false
    @Published public var deviceDescriptor: ScannerDeviceDescriptor? = nil
    @Published public var deviceStatusText: String = "Поиск сканера..."
    
    // Input tab settings
    @Published public var mediaMode: MediaMode = .color
    @Published public var paperSize: PaperSize = .a4
    @Published public var previewResolution: Int = 300
    @Published public var scanResolution: Int = 300
    @Published public var rotationDegrees: Int = 0
    @Published public var autoDeskew: Bool = false
    @Published public var flipHorizontal: Bool = false
    
    // Crop tab settings
    @Published public var cropRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1) // normalized 0...1
    @Published public var cropDeskewAngle: Double = 0.0
    
    // Filter & Color settings
    @Published public var filters = FilterOptions()
    
    // Output tab settings
    @Published public var outputFolderURL: URL = {
        let docs = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Pictures")
        return docs
    }()
    @Published public var exportFormat: ExportFormat = .pdf
    @Published public var autoNaming: Bool = true
    @Published public var fileNamePattern: String = "Scan_YYYY-MM-DD-0001"
    @Published public var isMultiPagePDF: Bool = true
    @Published public var jpegQuality: Double = 0.9
    @Published public var autoOpenAfterSave: Bool = true
    
    // Settings tab
    @Published public var appTheme: String = "По умолчанию"
    @Published public var logLines: [String] = []
    
    // Scanned data
    @Published public var scannedPages: [ScannedPage] = []
    @Published public var selectedPageIndex: Int = 0
    
    // Scan execution
    @Published public var isScanning: Bool = false
    @Published public var isCancelling: Bool = false
    @Published public var scanProgressBytes: Int = 0
    @Published public var scanStatusMessage: String = "Готов к работе"
    @Published public var lastErrorMessage: String? = nil
    @Published public var showErrorAlert: Bool = false
    @Published public var showSuccessToast: Bool = false
    @Published public var successToastText: String = ""
    
    // Canvas interaction
    @Published public var zoomScale: CGFloat = 1.0
    @Published public var panOffset: CGSize = .zero
    
    private var checkTimer: Timer?
    
    public init() {
        checkDeviceConnection()
        startPeriodicCheck()
        loadReferenceScanIfExists()
    }
    
    public func log(_ msg: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let timestamp = formatter.string(from: Date())
        let line = "[\(timestamp)] \(msg)"
        logLines.append(line)
        if logLines.count > 100 {
            logLines.removeFirst(logLines.count - 100)
        }
    }
    
    private func loadReferenceScanIfExists() {
        guard let samplePath = ProcessInfo.processInfo.environment["HP_SCAN_SAMPLE_PATH"],
              FileManager.default.fileExists(atPath: samplePath),
              let data = try? Data(contentsOf: URL(fileURLWithPath: samplePath)),
              let img = NSImage(data: data) else {
            return
        }
        let page = ScannedPage(rawJPEG: data, originalImage: img, dpi: 300, timestamp: Date())
        scannedPages.append(page)
        selectedPageIndex = 0
        log("Загружен предыдущий скан: \(img.size.width)x\(img.size.height)")
    }
    
    public func startPeriodicCheck() {
        checkTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, !self.isScanning else { return }
                self.checkDeviceConnection()
            }
        }
    }
    
    public func checkDeviceConnection() {
        DispatchQueue.global(qos: .userInitiated).async {
            let dev = HPScanner.findConnectedDevice()
            Task { @MainActor in
                if let dev = dev {
                    self.isDeviceConnected = true
                    self.deviceDescriptor = dev
                    self.deviceStatusText = "HP Deskjet F2400 (USB 03f0:7611) — Подключен"
                } else {
                    self.isDeviceConnected = false
                    self.deviceDescriptor = nil
                    self.deviceStatusText = "Сканер не подключен"
                }
            }
        }
    }
    
    public var currentPage: ScannedPage? {
        guard !scannedPages.isEmpty, selectedPageIndex >= 0, selectedPageIndex < scannedPages.count else {
            return nil
        }
        return scannedPages[selectedPageIndex]
    }
    
    public var currentProcessedImage: NSImage? {
        guard let page = currentPage else { return nil }
        return ImageProcessor.process(
            image: page.originalImage,
            mediaMode: mediaMode,
            rotationDegrees: rotationDegrees,
            flipHorizontal: flipHorizontal,
            cropRectNormalized: displayMode == .croppedArea ? cropRect : CGRect(x: 0, y: 0, width: 1, height: 1),
            filters: filters
        )
    }
    
    public var currentMetricsText: String {
        guard let img = currentProcessedImage,
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return "На выходе: нет изображения"
        }
        let dpi = Double(currentPage?.dpi ?? scanResolution)
        let wPx = rep.pixelsWide
        let hPx = rep.pixelsHigh
        let wMm = Int(Double(wPx) / dpi * 25.4)
        let hMm = Int(Double(hPx) / dpi * 25.4)
        let rawMB = Double(wPx * hPx * 3) / (1024.0 * 1024.0)
        return String(format: "На выходе: %d×%d px • %d dpi • %d×%d мм • %.1f МБ", wPx, hPx, Int(dpi), wMm, hMm, rawMB)
    }
    
    public func startScan(isPreview: Bool = false) {
        guard !isScanning else { return }
        let res = isPreview ? previewResolution : scanResolution
        let extents = paperSize.extents(for: res)
        let params = ScanParameters(resolution: res, extentX: extents.x, extentY: extents.y)
        
        isScanning = true
        isCancelling = false
        scanProgressBytes = 0
        scanStatusMessage = isPreview ? "Предпросмотр: запуск..." : "Сканирование: подготовка..."
        log("Старт \(isPreview ? "быстрого предпросмотра" : "сканирования"): \(res) DPI, \(extents.x)x\(extents.y)")
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let jpegData = try HPScanner.shared.performScan(params: params) { bytes, msg in
                    Task { @MainActor in
                        self.scanProgressBytes = bytes
                        self.scanStatusMessage = msg
                    }
                }
                
                guard let image = NSImage(data: jpegData) else {
                    throw NSError(domain: "HPScan", code: 100, userInfo: [NSLocalizedDescriptionKey: "Не удалось декодировать полученный JPEG"])
                }
                
                Task { @MainActor in
                    let page = ScannedPage(rawJPEG: jpegData, originalImage: image, dpi: res, timestamp: Date())
                    if isPreview {
                        // In preview mode, replace current page if exists, or append
                        if self.scannedPages.isEmpty {
                            self.scannedPages.append(page)
                            self.selectedPageIndex = 0
                        } else {
                            self.scannedPages[self.selectedPageIndex] = page
                        }
                    } else {
                        self.scannedPages.append(page)
                        self.selectedPageIndex = self.scannedPages.count - 1
                    }
                    self.isScanning = false
                    self.scanStatusMessage = "Сканирование завершено успешно"
                    self.log("Сканирование успешно: получено \(jpegData.count) байт")
                    
                    if !isPreview && self.autoOpenAfterSave {
                        self.autoSaveAndOpen()
                    }
                }
            } catch {
                Task { @MainActor in
                    self.isScanning = false
                    self.lastErrorMessage = error.localizedDescription
                    self.showErrorAlert = true
                    self.log("Ошибка сканирования: \(error.localizedDescription)")
                }
            }
        }
    }
    
    public func cancelScan() {
        guard isScanning else { return }
        isCancelling = true
        scanStatusMessage = "Отмена сканирования..."
        HPScanner.shared.isCancelled = true
        log("Пользователь отменил сканирование")
    }
    
    public func resetCrop() {
        cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        cropDeskewAngle = 0.0
    }
    
    public func rotateCW() {
        rotationDegrees = (rotationDegrees + 90) % 360
    }
    
    public func rotateCCW() {
        rotationDegrees = (rotationDegrees + 270) % 360
    }
    
    public func zoomIn() {
        zoomScale = min(4.0, zoomScale * 1.25)
    }
    
    public func zoomOut() {
        zoomScale = max(0.25, zoomScale / 1.25)
    }
    
    public func zoomFitToWindow() {
        zoomScale = 1.0
        panOffset = .zero
    }
    
    public func clearAllPages() {
        scannedPages.removeAll()
        selectedPageIndex = 0
        resetCrop()
        filters.reset()
    }
    
    public func deleteCurrentPage() {
        guard !scannedPages.isEmpty else { return }
        scannedPages.remove(at: selectedPageIndex)
        if selectedPageIndex >= scannedPages.count {
            selectedPageIndex = max(0, scannedPages.count - 1)
        }
    }
    
    public func generateTargetFileName(extension ext: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        let timestamp = formatter.string(from: Date())
        return "Scan_\(timestamp).\(ext)"
    }
    
    public func saveDocument() {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.directoryURL = outputFolderURL
        panel.nameFieldStringValue = generateTargetFileName(extension: exportFormat.fileExtension)
        panel.allowedContentTypes = [exportFormat.utType]
        
        panel.begin { response in
            if response == .OK, let targetURL = panel.url {
                self.saveToURL(targetURL)
            }
        }
    }
    
    public func autoSaveAndOpen() {
        let fileName = generateTargetFileName(extension: exportFormat.fileExtension)
        let targetURL = outputFolderURL.appendingPathComponent(fileName)
        saveToURL(targetURL)
        if autoOpenAfterSave {
            NSWorkspace.shared.open(targetURL)
        }
    }
    
    public func saveToURL(_ targetURL: URL) {
        guard !scannedPages.isEmpty else { return }
        
        let processedImages = scannedPages.map { page in
            ImageProcessor.process(
                image: page.originalImage,
                mediaMode: self.mediaMode,
                rotationDegrees: self.rotationDegrees,
                flipHorizontal: self.flipHorizontal,
                cropRectNormalized: self.cropRect,
                filters: self.filters
            )
        }
        
        let dpi = Double(currentPage?.dpi ?? scanResolution)
        
        if exportFormat == .pdf {
            if let pdfData = PDFGenerator.createPDF(from: processedImages, dpi: dpi) {
                try? pdfData.write(to: targetURL)
                showSuccess("Сохранено в PDF: \(targetURL.lastPathComponent)")
                log("PDF успешно сохранен: \(targetURL.path)")
            }
        } else {
            // Save current page in image format
            if let currentImg = currentProcessedImage,
               let data = ImageProcessor.exportData(image: currentImg, format: exportFormat, jpegQuality: jpegQuality, dpi: dpi) {
                try? data.write(to: targetURL)
                showSuccess("Изображение сохранено: \(targetURL.lastPathComponent)")
                log("Изображение сохранено: \(targetURL.path)")
            }
        }
    }
    
    private func showSuccess(_ text: String) {
        successToastText = text
        showSuccessToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            self.showSuccessToast = false
        }
    }
}
