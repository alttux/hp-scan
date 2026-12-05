import AppKit
import SwiftUI

public struct SidebarTabsView: View {
    @ObservedObject var state = AppState.shared
    
    public init() {}
    
    public var body: some View {
        VStack(spacing: 0) {
            // Tab Selector bar
            tabBar
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 6)
            
            Divider()
            
            // Tab Content
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch state.selectedTab {
                    case .input:
                        InputTabView(state: state)
                    case .crop:
                        CropTabView(state: state)
                    case .filter:
                        FilterTabView(state: state)
                    case .color:
                        ColorTabView(state: state)
                    case .output:
                        OutputTabView(state: state)
                    case .settings:
                        SettingsTabView(state: state)
                    }
                }
                .padding(14)
            }
        }
        .frame(minWidth: 320, idealWidth: 360, maxWidth: 420)
        .background(Color(nsColor: .windowBackgroundColor))
    }
    
    private var tabBar: some View {
        Picker("", selection: $state.selectedTab) {
            ForEach(SidebarTab.allCases) { tab in
                Text(tab.rawValue).tag(tab)
            }
        }
        .pickerStyle(.segmented)
    }
}

// MARK: - Section Header Component
struct SectionHeader: View {
    let title: String
    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.secondary)
            Spacer()
        }
        .padding(.top, 6)
        .padding(.bottom, 2)
    }
}

// MARK: - Input Tab
struct InputTabView: View {
    @ObservedObject var state: AppState
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Источник")
            
            LabeledContent("Источник:") {
                HStack(spacing: 6) {
                    Circle()
                        .fill(state.isDeviceConnected ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                    Text(state.isDeviceConnected ? "DeskJet F2400" : "Не подключен")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Button {
                        state.checkDeviceConnection()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Обновить подключение к сканеру")
                }
            }
            
            LabeledContent("Носитель:") {
                Picker("", selection: $state.mediaMode) {
                    ForEach(MediaMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .labelsHidden()
            }
            
            LabeledContent("Размер носителя:") {
                Picker("", selection: $state.paperSize) {
                    ForEach(PaperSize.allCases) { size in
                        Text(size.rawValue).tag(size)
                    }
                }
                .labelsHidden()
            }
            
            Divider().padding(.vertical, 4)
            SectionHeader(title: "Качество")
            
            LabeledContent("Разрешение при просмотре:") {
                Picker("", selection: $state.previewResolution) {
                    Text("Авто (300 dpi)").tag(300)
                    Text("150 dpi").tag(150)
                    Text("75 dpi").tag(75)
                }
                .labelsHidden()
            }
            
            LabeledContent("Разрешение сканирования:") {
                Picker("", selection: $state.scanResolution) {
                    Text("Авто (300 dpi)").tag(300)
                    Text("150 dpi (Быстро)").tag(150)
                    Text("600 dpi (Высокое)").tag(600)
                    Text("75 dpi (Черновик)").tag(75)
                }
                .labelsHidden()
            }
            
            Divider().padding(.vertical, 4)
            SectionHeader(title: "Ориентация")
            
            LabeledContent("Поворот:") {
                Picker("", selection: $state.rotationDegrees) {
                    Text("Нет (0°)").tag(0)
                    Text("90° вправо").tag(90)
                    Text("180°").tag(180)
                    Text("270° влево").tag(270)
                }
                .labelsHidden()
            }
            
            Toggle("Авто наклон", isOn: $state.autoDeskew)
            Toggle("Отразить по горизонтали", isOn: $state.flipHorizontal)
            
            Divider().padding(.vertical, 4)
            SectionHeader(title: "Файлы")
            
            LabeledContent("Папка по умолчанию:") {
                HStack {
                    Text(state.outputFolderURL.lastPathComponent)
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button {
                        chooseFolder()
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.borderless)
                }
            }
            
            LabeledContent("Тип файла:") {
                Picker("", selection: $state.exportFormat) {
                    ForEach(ExportFormat.allCases) { fmt in
                        Text(fmt.rawValue).tag(fmt)
                    }
                }
                .labelsHidden()
            }
        }
    }
    
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            state.outputFolderURL = url
        }
    }
}

// MARK: - Crop Tab
struct CropTabView: View {
    @ObservedObject var state: AppState
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Положение")
            
            LabeledContent("Размер рамки кадрирования:") {
                Picker("", selection: Binding(
                    get: {
                        if state.cropRect == CGRect(x: 0, y: 0, width: 1, height: 1) {
                            return "Авто"
                        } else {
                            return "Вручную"
                        }
                    },
                    set: { val in
                        if val == "Авто" {
                            state.resetCrop()
                        }
                    }
                )) {
                    Text("Авто").tag("Авто")
                    Text("Вручную").tag("Вручную")
                }
                .labelsHidden()
            }
            
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Наклон:")
                    Spacer()
                    Text(String(format: "%.2f°", state.cropDeskewAngle))
                        .foregroundColor(.secondary)
                        .font(.system(size: 12, design: .monospaced))
                }
                Slider(value: $state.cropDeskewAngle, in: -10.0...10.0, step: 0.1)
            }
            
            Divider().padding(.vertical, 4)
            SectionHeader(title: "Параметры по умолчанию")
            
            Button("Сбросить рамку") {
                state.resetCrop()
            }
            .buttonStyle(.bordered)
            
            Text("Вы можете изменять размер и двигать рамку прямо на области предпросмотра справа.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - Filter Tab
struct FilterTabView: View {
    @ObservedObject var state: AppState
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Резкость и четкость")
            
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Повышение резкости:")
                    Spacer()
                    Text(String(format: "%.1f", state.filters.sharpness))
                        .foregroundColor(.secondary)
                        .font(.system(size: 12, design: .monospaced))
                }
                Slider(value: $state.filters.sharpness, in: 0.0...2.0, step: 0.1)
            }
            
            Button("Сбросить фильтры") {
                state.filters.sharpness = 0.0
            }
            .buttonStyle(.bordered)
            .padding(.top, 4)
        }
    }
}

// MARK: - Color Tab
struct ColorTabView: View {
    @ObservedObject var state: AppState
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Цветокоррекция")
            
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Яркость:")
                    Spacer()
                    Text(String(format: "%+.2f", state.filters.brightness))
                        .foregroundColor(.secondary)
                        .font(.system(size: 12, design: .monospaced))
                }
                Slider(value: $state.filters.brightness, in: -0.5...0.5, step: 0.02)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Контраст:")
                    Spacer()
                    Text(String(format: "%.2f", state.filters.contrast))
                        .foregroundColor(.secondary)
                        .font(.system(size: 12, design: .monospaced))
                }
                Slider(value: $state.filters.contrast, in: 0.5...2.0, step: 0.05)
            }
            
            if state.mediaMode == .color {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Насыщенность:")
                        Spacer()
                        Text(String(format: "%.2f", state.filters.saturation))
                            .foregroundColor(.secondary)
                            .font(.system(size: 12, design: .monospaced))
                    }
                    Slider(value: $state.filters.saturation, in: 0.0...2.0, step: 0.05)
                }
            }
            
            if state.mediaMode == .blackAndWhite {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Порог бинаризации (текст):")
                        Spacer()
                        Text(String(format: "%.2f", state.filters.threshold))
                            .foregroundColor(.secondary)
                            .font(.system(size: 12, design: .monospaced))
                    }
                    Slider(value: $state.filters.threshold, in: 0.1...0.9, step: 0.05)
                }
            }
            
            Button("Сбросить цвет") {
                state.filters.brightness = 0.0
                state.filters.contrast = 1.0
                state.filters.saturation = 1.0
                state.filters.threshold = 0.5
            }
            .buttonStyle(.bordered)
            .padding(.top, 4)
        }
    }
}

// MARK: - Output Tab
struct OutputTabView: View {
    @ObservedObject var state: AppState
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Сохранение файлов")
            
            LabeledContent("Папка по умолчанию:") {
                HStack {
                    Text(state.outputFolderURL.path)
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button {
                        chooseFolder()
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.borderless)
                }
            }
            
            LabeledContent("Формат файла:") {
                Picker("", selection: $state.exportFormat) {
                    ForEach(ExportFormat.allCases) { fmt in
                        Text(fmt.rawValue).tag(fmt)
                    }
                }
                .labelsHidden()
            }
            
            Toggle("Автозадание имени файла", isOn: $state.autoNaming)
            
            if state.exportFormat == .pdf {
                Divider().padding(.vertical, 4)
                SectionHeader(title: "Параметры PDF")
                
                Toggle("Многостраничный PDF", isOn: $state.isMultiPagePDF)
                    .help("Объединять отсканированные страницы в один документ")
                
                LabeledContent("Страниц в документе:") {
                    Text("\(max(1, state.scannedPages.count)) стр.")
                        .foregroundColor(.secondary)
                }
            } else {
                Divider().padding(.vertical, 4)
                SectionHeader(title: "Качество изображения")
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Качество JPEG:")
                        Spacer()
                        Text("\(Int(state.jpegQuality * 100))%")
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $state.jpegQuality, in: 0.5...1.0, step: 0.05)
                }
            }
            
            Toggle("Автооткрытие сохраненного файла", isOn: $state.autoOpenAfterSave)
        }
    }
    
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            state.outputFolderURL = url
        }
    }
}

// MARK: - Settings Tab
struct SettingsTabView: View {
    @ObservedObject var state: AppState
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Диагностика USB и сканера")
            
            LabeledContent("Устройство:") {
                Text(state.deviceDescriptor?.name ?? "HP Deskjet F2400 Series")
                    .font(.system(size: 12, weight: .medium))
            }
            
            LabeledContent("USB VID / PID:") {
                Text("0x03F0 : 0x7611")
                    .font(.system(size: 12, design: .monospaced))
            }
            
            LabeledContent("Серийный номер:") {
                Text(state.deviceDescriptor?.serial ?? "—")
                    .font(.system(size: 12, design: .monospaced))
            }
            
            LabeledContent("Протокол:") {
                Text("DOT4 (IEEE-1284.4) / SCL")
                    .font(.system(size: 12))
            }
            
            SectionHeader(title: "Журнал операций")
            
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(state.logLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(6)
            }
            .frame(height: 120)
            .background(Color(nsColor: .textBackgroundColor))
            .cornerRadius(6)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3), lineWidth: 1))
        }
    }
}
