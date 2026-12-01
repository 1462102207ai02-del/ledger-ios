import Foundation
import AppIntents

/// 收支类型在快捷指令里的下拉选项。
/// 不直接让 RecordType 遵循 AppEnum：Models.swift 也被 Widget target 编译，
/// 把 AppIntents 依赖带进扩展没有必要。
enum ShortcutRecordType: String, AppEnum {
    case expense = "expense"
    case income = "income"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "收支类型"
    static let caseDisplayRepresentations: [ShortcutRecordType: DisplayRepresentation] = [
        .expense: "支出",
        .income: "收入"
    ]

    var recordType: RecordType { self == .income ? .income : .expense }
}

/// 「记一笔」动作：出现在快捷指令 App 的动作列表、聚焦搜索与 Siri 中。
/// 代码必须直接放在主 App target（不是 framework / 扩展），Xcode 才能在构建期
/// 静态提取出 App Intents 元数据；默认后台运行，不会把 App 拉到前台。
struct AddRecordIntent: AppIntent {
    static let title: LocalizedStringResource = "记一笔"
    static let description = IntentDescription("在快捷记账里记录一笔收支，无需打开 App。")

    // @Parameter 用「属性包装器自带参数」初始化，不能写成 `= 默认值`：
    // 那会去调 init(wrappedValue:) 而框架没有提供，编译期直接报 extra argument。
    // 非 Optional 参数由系统在运行快捷指令时向用户索取，Optional 参数天然为 nil。
    @Parameter(title: "金额") var amount: Double
    @Parameter(title: "收支类型") var type: ShortcutRecordType
    @Parameter(title: "分类项目") var category: String?
    @Parameter(title: "支付/收款渠道") var method: String?
    @Parameter(title: "备注") var note: String?
    /// 日期用字符串传，与 URL 参数完全同一套解析（快捷指令里用「格式化日期」动作生成即可）。
    @Parameter(title: "日期时间") var date: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount > 0 else {
            return .result(dialog: "金额无效，请传入大于 0 的金额。")
        }
        let draft = ShortcutDraft(amount: amount,
                                  type: type.recordType,
                                  categoryName: category,
                                  methodName: method,
                                  note: note ?? "",
                                  date: ShortcutDraftParser.date(from: date))
        // 与手动记账共用同一个 DataStore 实例：分组收编、落库、小组件刷新走完全相同的路径。
        let store = DataStore.shared
        let resolved = draft.resolve(using: store)
        store.absorbCustomSelections(categoryName: resolved.category,
                                     type: draft.type,
                                     methodName: resolved.method)
        store.addRecord(draft.makeTransaction(using: store))
        return .result(dialog: "已记入\(draft.type.rawValue) \(Money.string(draft.amount))（\(resolved.category)）")
    }
}

/// App Shortcuts：安装后无需用户手动设置，快捷指令 / 聚焦 / Siri 直接可发现。
struct LedgerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddRecordIntent(),
            phrases: [
                "用\(.applicationName)记一笔",
                "\(.applicationName)记一笔",
                "用\(.applicationName)记账"
            ],
            shortTitle: "记一笔",
            systemImageName: "plus.circle"
        )
    }
}
