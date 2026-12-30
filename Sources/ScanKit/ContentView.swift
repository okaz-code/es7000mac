import AppKit
import SwiftUI

public struct ContentView: View {
    @ObservedObject var model: ScannerModel

    public init(model: ScannerModel) { self.model = model }

    public var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                settings
                Divider()
                actions.padding(16)
            }
            .frame(width: 310)
            Divider()
            PreviewCanvas(model: model)
                .padding(20)
                .background(Color(nsColor: .underPageBackgroundColor))
        }
        .frame(minWidth: 780, minHeight: 640)
        .task { await model.checkConnection() }
    }

    private var settings: some View {
        Form {
            Section {
                HStack {
                    Image(systemName: statusIcon).foregroundStyle(statusColor)
                    Text(statusText).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { Task { await model.checkConnection() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("スキャナをもう一度探す")
                    .accessibilityLabel("スキャナをもう一度探す")
                }
            }
            Section("読み取り") {
                Picker("範囲", selection: $model.paper) {
                    ForEach(PaperSize.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("色", selection: $model.mode) {
                    ForEach(ColorMode.allCases) { Text($0.label).tag($0) }
                }
                Picker("解像度", selection: $model.dpi) {
                    ForEach(ScanRequest.resolutions, id: \.self) { Text("\($0) dpi").tag($0) }
                }
                LabeledContent("大きさ") { Text(sizeText).foregroundStyle(.secondary) }
            }
            Section("保存") {
                Picker("形式", selection: $model.format) {
                    ForEach(OutputFormat.allCases) { Text($0.rawValue).tag($0) }
                }
                TextField("名前", text: $model.fileName, prompt: Text("日時を自動で付ける"))
                LabeledContent("保存先") {
                    Button(model.folder.lastPathComponent, action: chooseFolder)
                        .help(model.folder.path)
                }
            }
        }
        .formStyle(.grouped)
        .disabled(model.isBusy)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let activity = model.activity {
                Text(activityText(activity)).font(.callout)
                if activity == .saving || model.progress == 0 {
                    ProgressView().progressViewStyle(.linear)
                } else {
                    ProgressView(value: model.progress)
                }
                Button("中止", role: .cancel, action: model.cancel)
                    .keyboardShortcut(.cancelAction)
                    .disabled(activity == .saving)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                if let message = model.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red).font(.callout).textSelection(.enabled)
                } else if let url = model.lastSaved {
                    HStack {
                        Label(url.lastPathComponent, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green).font(.callout).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Finderで表示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            .controlSize(.small)
                    }
                }
                HStack {
                    Button("プレビュー", action: model.startPreview)
                        .keyboardShortcut("p", modifiers: .command)
                    Spacer()
                    Button("スキャンして保存", action: model.startScan)
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
            }
        }
    }

    private var statusText: String {
        switch model.connection {
        case .checking: return "スキャナを探しています…"
        case .ready: return "ES-7000H 接続済み"
        case .unavailable(let reason): return reason
        }
    }
    private var statusIcon: String {
        switch model.connection {
        case .checking: return "magnifyingglass"
        case .ready: return "checkmark.circle.fill"
        case .unavailable: return "exclamationmark.triangle.fill"
        }
    }
    private var statusColor: Color {
        switch model.connection {
        case .checking: return .secondary
        case .ready: return .green
        case .unavailable: return .orange
        }
    }

    private var sizeText: String {
        let p = model.request.pixelSize
        let bytes = ByteCountFormatter.string(fromByteCount: model.request.rawByteCount, countStyle: .file)
        return String(format: "%.0f×%.0f mm\n%d×%d px\n非圧縮 %@",
                      model.area.width, model.area.height, p.width, p.height, bytes)
    }

    private func activityText(_ activity: ScannerModel.Activity) -> String {
        switch activity {
        case .saving: return "保存しています…"
        case .preview, .scan:
            guard model.progress > 0 else { return "スキャナを準備しています…" }
            let name = activity == .preview ? "プレビュー中" : "読み取り中"
            return "\(name)… \(Int(model.progress * 100))%"
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "選択"
        panel.directoryURL = model.folder
        if panel.runModal() == .OK, let url = panel.url { model.folder = url }
    }
}
