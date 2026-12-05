import AppKit
import SwiftUI

public struct SidebarTabsView: View {
    @ObservedObject var state = AppState.shared
    @Namespace private var tabNamespace

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            tabBar
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, 20)
            }
            .liquidScrollEdgeSoft()
        }
    }

    private var tabBar: some View {
        LiquidGlassGroup(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(SidebarTab.allCases) { tab in
                    let isSelected = state.selectedTab == tab
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            state.selectedTab = tab
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.symbolName)
                                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                            Text(tab.shortTitle)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(isSelected ? .primary : .secondary)
                    .modifier(SidebarTabPillModifier(isSelected: isSelected, namespace: tabNamespace, id: tab))
                    .help(tab.rawValue)
                }
            }
            .padding(4)
            .liquidGlassCard(cornerRadius: 16)
        }
    }
}

private struct SidebarTabPillModifier: ViewModifier {
    let isSelected: Bool
    let namespace: Namespace.ID
    let id: SidebarTab

    func body(content: Content) -> some View {
        if isSelected {
            if #available(macOS 26.0, *) {
                content
                    .glassEffect(.regular.tint(Color.accentColor.opacity(0.22)).interactive(), in: .rect(cornerRadius: 12))
                    .glassEffectID(id, in: namespace)
            } else {
                content
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.accentColor.opacity(0.16))
                    )
            }
        } else {
            content
        }
    }
}

// MARK: - Section Card & Header Components
struct SectionHeader: View {
    let title: String
    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .bold))
                .tracking(0.5)
                .foregroundColor(.secondary)
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }
}

struct GlassSectionCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title)
            VStack(alignment: .leading, spacing: 11) {
                content
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.quaternary.opacity(0.35))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
        }
    }
}

// MARK: - Input Tab
struct InputTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GlassSectionCard(title: "Источник") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(state.isDeviceConnected ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                        .shadow(color: (state.isDeviceConnected ? Color.green : Color.red).opacity(0.6), radius: 4)
                    Text(state.isDeviceConnected ? "DeskJet F2400" : "Не подключен")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button {
                        state.checkDeviceConnection()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .liquidGlassButton()
                    .controlSize(.small)
                    .help("Обновить подключение к сканеру")
                }

                Divider().opacity(0.5)

                LabeledContent("Носитель:") {
                    Picker("", selection: $state.mediaMode) {
                        ForEach(MediaMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                }

                LabeledContent("Размер:") {
                    Picker("", selection: $state.paperSize) {
                        ForEach(PaperSize.allCases) { size in
                            Text(size.rawValue).tag(size)
                        }
                    }
                    .labelsHidden()
                }
            }

            GlassSectionCard(title: "Качество") {
                LabeledContent("Просмотр:") {
                    Picker("", selection: $state.previewResolution) {
                        Text("Авто (300 dpi)").tag(300)
                        Text("150 dpi").tag(150)
                        Text("75 dpi").tag(75)
                    }
                    .labelsHidden()
                }

                LabeledContent("Сканирование:") {
                    Picker("", selection: $state.scanResolution) {
                        Text("Авто (300 dpi)").tag(300)
                        Text("150 dpi (Быстро)").tag(150)
                        Text("600 dpi (Высокое)").tag(600)
                        Text("75 dpi (Черновик)").tag(75)
                    }
                    .labelsHidden()
                }
            }

            GlassSectionCard(title: "Ориентация") {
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
            }

            GlassSectionCard(title: "Файлы") {
                LabeledContent("Папка:") {
                    HStack(spacing: 6) {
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
                        .liquidGlassButton()
                        .controlSize(.small)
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
            GlassSectionCard(title: "Положение") {
                LabeledContent("Рамка:") {
                    Picker("", selection: Binding(
                        get: {
                            state.cropRect == CGRect(x: 0, y: 0, width: 1, height: 1) ? "Авто" : "Вручную"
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
            }

            GlassSectionCard(title: "Управление") {
                Button("Сбросить рамку") {
                    state.resetCrop()
                }
                .liquidGlassButton()

                Text("Вы можете перетаскивать рамку кадрирования прямо на области предпросмотра справа.")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - Filter Tab
struct FilterTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        GlassSectionCard(title: "Резкость и четкость") {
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
            .liquidGlassButton()
            .padding(.top, 2)
        }
    }
}

// MARK: - Color Tab
struct ColorTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        GlassSectionCard(title: "Цветокоррекция") {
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
            .liquidGlassButton()
            .padding(.top, 2)
        }
    }
}

// MARK: - Output Tab
struct OutputTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GlassSectionCard(title: "Сохранение файлов") {
                LabeledContent("Папка:") {
                    HStack(spacing: 6) {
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
                        .liquidGlassButton()
                        .controlSize(.small)
                    }
                }

                LabeledContent("Формат:") {
                    Picker("", selection: $state.exportFormat) {
                        ForEach(ExportFormat.allCases) { fmt in
                            Text(fmt.rawValue).tag(fmt)
                        }
                    }
                    .labelsHidden()
                }

                Toggle("Автозадание имени файла", isOn: $state.autoNaming)
                Toggle("Автооткрытие сохраненного файла", isOn: $state.autoOpenAfterSave)
            }

            if state.exportFormat == .pdf {
                GlassSectionCard(title: "Параметры PDF") {
                    Toggle("Многостраничный PDF", isOn: $state.isMultiPagePDF)
                        .help("Объединять отсканированные страницы в один документ")

                    LabeledContent("Страниц:") {
                        Text("\(max(1, state.scannedPages.count)) стр.")
                            .foregroundColor(.secondary)
                    }
                }
            } else {
                GlassSectionCard(title: "Качество изображения") {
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

// MARK: - Settings Tab
struct SettingsTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GlassSectionCard(title: "Диагностика USB и сканера") {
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
            }

            GlassSectionCard(title: "Журнал операций") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(state.logLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(4)
                }
                .frame(height: 140)
            }
        }
    }
}
