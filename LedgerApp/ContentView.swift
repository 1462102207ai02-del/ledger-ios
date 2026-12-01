import SwiftUI

enum AppTab: Int {
    case add = 0
    case records = 1
    case statistics = 2
    case settings = 3
}

/// 主屏长按快捷菜单（Home Screen Quick Actions）的 type 常量。
/// 与 Info.plist 的 UIApplicationShortcutItems 里声明的字符串保持一致。
enum QuickActions {
    static let addRecord = "com.mazexin.Bookkeeping.add"
}

struct ContentView: View {
    @State private var selection: AppTab = .add
    /// 小组件点进来时递增，让「记一笔」自动聚焦金额输入框。
    @State private var addFocusToken = 0
    /// URL Scheme 带参数进来时，把草稿交给「记一笔」页预填（辅路径，会打开 App）。
    @State private var pendingDraft: ShortcutDraft?
    @State private var draftToken = 0
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // iOS 15+ 滚动内容经过底栏时，系统会把 TabBar 切成透明的
        // scrollEdgeAppearance，导致列表文字从底栏背后透出。
        // 这里强制指定不透明外观，覆盖该行为（systemBackground 自动适配深浅色）。
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor.systemBackground
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some View {
        TabView(selection: $selection) {
            AddRecordView(focusToken: addFocusToken,
                          draft: pendingDraft,
                          draftToken: draftToken)
                .tabItem { Label("记一笔", systemImage: "plus.circle.fill") }
                .tag(AppTab.add)
            RecordsView()
                .tabItem { Label("明细", systemImage: "list.bullet") }
                .tag(AppTab.records)
            StatisticsView()
                .tabItem { Label("统计", systemImage: "chart.bar.fill") }
                .tag(AppTab.statistics)
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        .onOpenURL { url in
            guard url.scheme?.lowercased() == "ledger" else { return }
            if url.host == "add" {
                // 无参数（小组件的 ledger://add）时 draft 为 nil，只切页 + 聚焦，保持旧行为。
                if let draft = ShortcutDraftParser.from(url: url) {
                    pendingDraft = draft
                    draftToken += 1
                }
                selection = .add
                addFocusToken += 1
            }
        }
        // 主屏长按快捷菜单「记一笔」：冷启动（onAppear + 首次 active）与热启动都走这里消费。
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            consumeQuickActionIfNeeded()
        }
        .onAppear { consumeQuickActionIfNeeded() }
    }

    /// 长按图标 → 「记一笔」：与小组件点进来同一行为 —— 切到记一笔页并聚焦金额。
    /// 系统把快捷项挂在 UIApplication.shared.shortcutItem 上，读完即清，
    /// 冷启动时该项在场景变 active 前就已就位，onAppear / onChange 两个入口任一命中即可。
    private func consumeQuickActionIfNeeded() {
        guard let item = UIApplication.shared.shortcutItem,
              item.type == QuickActions.addRecord else { return }
        UIApplication.shared.shortcutItem = nil
        selection = .add
        addFocusToken += 1
    }
}
