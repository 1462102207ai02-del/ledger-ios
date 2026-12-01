import Foundation

/// 外部入口（快捷指令的 App Intents / URL Scheme）传入的一笔记账草稿。
/// 只描述「要记什么」，不碰磁盘：真正落库统一由 DataStore 走一遍，
/// 这样分组收编、小组件快照、Widget 刷新都和手动记账完全一致。
struct ShortcutDraft {
    var amount: Double
    var type: RecordType
    var categoryName: String?
    var methodName: String?
    var note: String
    var date: Date?

    /// 快捷指令不传分类项目时的固定落账项目：统一记「杂项」。
    /// 不再兜底到分组第一项（如「餐饮」），避免快捷指令账目悄悄污染分类统计；
    /// 「杂项」不存在时由 absorbCustomSelections 自动收编创建。
    static let fallbackCategoryName = "杂项"

    /// 分类缺省固定「杂项」，渠道缺省取对应分组第一项，与「记一笔」页 setupDefaults 一致。
    func resolve(using store: DataStore) -> (category: String, method: String) {
        let category = trimmed(categoryName) ?? Self.fallbackCategoryName
        let method = trimmed(methodName)
            ?? store.methodList(type.methodGroup).first?.name
            ?? ""
        return (category, method)
    }

    func makeTransaction(using store: DataStore) -> Transaction {
        let resolved = resolve(using: store)
        return Transaction(type: type,
                           categoryName: resolved.category,
                           amount: amount,
                           paymentMethodName: resolved.method,
                           date: date ?? Date(),
                           note: note.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func trimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let t = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

/// URL 参数解析。
/// 格式：ledger://add?amount=32&type=expense&category=餐饮&method=微信&note=午饭&date=2026-12-01T12:30
/// 参数名大小写不敏感；中文由 URLComponents 自动解码；缺字段走默认值。
/// 金额非法或缺失时返回 nil —— 上层仍保持「只切到记一笔页」的旧行为，小组件跳转不受影响。
enum ShortcutDraftParser {
    static func from(url: URL) -> ShortcutDraft? {
        guard url.scheme?.lowercased() == "ledger" else { return nil }
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }

        func value(_ key: String) -> String? {
            guard let raw = comps.queryItems?
                .first(where: { $0.name.caseInsensitiveCompare(key) == .orderedSame })?
                .value else { return nil }
            let decoded = raw.removingPercentEncoding ?? raw
            let t = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }

        guard let amountText = value("amount")?.replacingOccurrences(of: ",", with: ""),
              let amount = Double(amountText), amount > 0 else { return nil }

        let type: RecordType = {
            guard let raw = value("type")?.lowercased() else { return .expense }
            return (raw == "income" || raw == "收入" || raw == "1") ? .income : .expense
        }()

        return ShortcutDraft(amount: amount,
                             type: type,
                             categoryName: value("category"),
                             methodName: value("method"),
                             note: value("note") ?? "",
                             date: date(from: value("date")))
    }

    /// 同时接受 ISO8601（可带小数秒 / Z）与「yyyy-MM-dd HH:mm」「yyyy-MM-dd」。
    /// URL 与 App Intents 共用这一份解析，避免两条入口对日期格式理解不一致。
    static func date(from raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: raw) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: raw) { return d }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.dateFormat = "yyyy-MM-dd HH:mm"
        if let d = local.date(from: raw) { return d }
        local.dateFormat = "yyyy-MM-dd"
        return local.date(from: raw)
    }
}
