import ScanKit
import SwiftUI

@main
struct ES7000HScanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("ES-7000H スキャン", id: "main") {
            ContentView(model: delegate.model)
        }
        .defaultSize(width: 960, height: 820)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = ScannerModel(configDirectory: Bundle.main.resourceURL!.appendingPathComponent("sane.d"))

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// 読み取り中に終了するときは、スキャナを止めてから終わる。
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isBusy else { return .terminateNow }
        model.cancel()
        Task {
            await model.waitUntilIdle()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
