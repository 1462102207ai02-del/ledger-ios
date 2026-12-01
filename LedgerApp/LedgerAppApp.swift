import SwiftUI

@main
struct LedgerAppApp: App {
    /// 与 App Intents 共用同一实例：intent 在主 App 进程内后台运行时，
    /// 直接复用前台的内存账本，天然没有「两份快照互相覆盖」的问题。
    @StateObject private var store = DataStore.shared
    @Environment(\.scenePhase) private var scenePhase
    /// 主屏长按快捷菜单的接收端：SwiftUI 场景下只能通过 delegate 回调拿到快捷项。
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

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

/// 接收 Home Screen Quick Actions。
///   - 冷启动：didFinishLaunchingWithOptions 的 launchOptions[.shortcutItem]；
///   - 热启动：performActionFor 回调。
/// 两者都只做「暂存」，真正切页/聚焦由 ContentView 在场景 active 时消费。
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        if let item = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
            QuickActions.enqueue(item.type)
        }
        return true
    }

    func application(_ application: UIApplication,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        QuickActions.enqueue(shortcutItem.type)
        completionHandler(true)
    }
}
