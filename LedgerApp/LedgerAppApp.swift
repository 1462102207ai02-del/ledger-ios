import SwiftUI

@main
struct LedgerAppApp: App {
    /// 与 App Intents 共用同一实例：intent 在主 App 进程内后台运行时，
    /// 直接复用前台的内存账本，天然没有「两份快照互相覆盖」的问题。
    @StateObject private var store = DataStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                // 后台 intent 记完一笔后，用户切回 App 时把磁盘最新内容刷进内存与 UI。
                .onChange(of: scenePhase) { phase in
                    if phase == .active { store.reloadFromDisk() }
                }
        }
    }
}
