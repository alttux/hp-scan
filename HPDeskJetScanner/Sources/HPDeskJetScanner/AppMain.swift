import AppKit
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first {
            window.title = "HP DeskJet Scanner — F2400 Series"
            window.center()
            window.makeKeyAndOrderFront(nil)
        }
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

@main
struct HPDeskJetScannerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    init() {
        if CommandLine.arguments.contains("--test-scan") {
            DispatchQueue.global(qos: .userInitiated).async {
                Self.runCLIScan()
                exit(0)
            }
        }
    }
    
    static func runCLIScan() {
        print("=== HP DeskJet Scanner — Проверка сканирования ===")
        guard let dev = HPScanner.findConnectedDevice() else {
            print("ОШИБКА: Сканер не обнаружен на USB")
            exit(1)
        }
        print("Обнаружен сканер: \(dev.name) (S/N: \(dev.serial))")
        let params = ScanParameters(resolution: 300, extentX: 2480, extentY: 3507)
        do {
            print("Начало сканирования A4, 300 DPI...")
            let jpegData = try HPScanner.shared.performScan(params: params) { bytes, msg in
                if bytes > 0 && bytes % (256 * 1024) < 16384 {
                    print("  \(msg)")
                }
            }
            print("Сканирование завершено! Получено байт: \(jpegData.count)")
            let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            let outJpg = cwd.appendingPathComponent("app_test_scan.jpg")
            try jpegData.write(to: outJpg)
            print("Сохранено: \(outJpg.path)")
            
            if let img = NSImage(data: jpegData),
               let pdfData = PDFGenerator.createPDF(from: [img], dpi: 300.0) {
                let outPdf = cwd.appendingPathComponent("app_test_scan.pdf")
                try pdfData.write(to: outPdf)
                print("Сохранен PDF: \(outPdf.path)")
            }
            print("=== Проверка успешно пройдена ===")
        } catch {
            print("Ошибка при сканировании: \(error)")
            exit(1)
        }
    }
    
    var body: some Scene {
        WindowGroup("HP DeskJet Scanner") {
            ContentView()
        }
        .defaultSize(width: 1100, height: 760)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Новое сканирование") {
                    AppState.shared.startScan(isPreview: false)
                }
                .keyboardShortcut("s", modifiers: [.command])
                
                Button("Быстрый просмотр") {
                    AppState.shared.startScan(isPreview: true)
                }
                .keyboardShortcut("p", modifiers: [.command])
                
                Button("Сохранить документ...") {
                    AppState.shared.saveDocument()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }
        }
    }
}
