import SwiftUI

/// The Settings window (Command-Comma). Each tab is a grouped Form that sizes
/// cleanly to its content so the window shows no unnecessary scroll bar.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .typography: TypographySettings()
            case .appearance: AppearanceSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case typography
    case appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .typography: "Typography"
        case .appearance: "Appearance"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .typography: "textformat.size"
        case .appearance: "paintpalette"
        }
    }
}

struct GeneralSettings: View {
    @AppStorage("noteforge.defaultMode") private var defaultModeRaw: String = ViewMode.reader.rawValue
    @AppStorage("noteforge.showFrontmatter") private var showFrontmatter: Bool = true

    var body: some View {
        Section("Opening Files") {
            Picker("Default view mode", selection: $defaultModeRaw) {
                ForEach(ViewMode.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }
            Toggle("Show YAML frontmatter summary card", isOn: $showFrontmatter)
        }
    }
}

struct TypographySettings: View {
    @AppStorage("noteforge.readerFontFamily") private var readerFontFamilyRaw: String = ReaderFontFamily.sans.rawValue
    @AppStorage("noteforge.readerFontSize") private var readerFontSize: Double = 16
    @AppStorage("noteforge.readingWidth") private var readingWidthRaw: String = ReadingWidth.comfortable.rawValue
    @AppStorage("noteforge.editorFontSize") private var editorFontSize: Double = 14

    var body: some View {
        Section("Reader") {
            Picker("Font family", selection: $readerFontFamilyRaw) {
                ForEach(ReaderFontFamily.allCases) { family in
                    Text(family.title).tag(family.rawValue)
                }
            }
            Stepper(value: $readerFontSize, in: 13...22, step: 1) {
                HStack {
                    Text("Reader font size")
                    Spacer()
                    Text("\(Int(readerFontSize)) pt")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Picker("Reading column width", selection: $readingWidthRaw) {
                ForEach(ReadingWidth.allCases) { width in
                    Text(width.title).tag(width.rawValue)
                }
            }
        }

        Section("Editor") {
            Stepper(value: $editorFontSize, in: 12...20, step: 1) {
                HStack {
                    Text("Editor font size")
                    Spacer()
                    Text("\(Int(editorFontSize)) pt")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
    }
}
