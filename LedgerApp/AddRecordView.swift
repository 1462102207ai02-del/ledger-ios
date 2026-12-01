import SwiftUI
import Foundation

// MARK: - 平铺选择器的通用类型（记一笔页与编辑页共用）
/// 纯文字选项。
/// id 用项目名而不是每次新建的 UUID：选项数组是计算属性，父视图每次刷新都会重新生成，
/// 若 id 每次都变，LazyVGrid 的所有 cell 身份会全部失效并被重建，选中态与点击容易错乱。
struct PickerOption: Identifiable, Hashable {
    var id: String { name }
    let name: String
}

extension PickerOption {
    /// 现场输入的自定义名称还没落库时也放进选项首位，
    /// 避免再次打开弹窗时看不到当前选中态（记一笔页与编辑页共用）。
    static func list(from names: [String], current: String) -> [PickerOption] {
        var options = names.map { PickerOption(name: $0) }
        if !current.isEmpty && !options.contains(where: { $0.name == current }) {
            options.insert(PickerOption(name: current), at: 0)
        }
        return options
    }
}

enum PickerKind: Identifiable {
    case category
    /// 渠道选择器：标题、图标与选项由当前收支类型决定，不再写死成「支付方式」。
    case method

    var id: String {
        switch self {
        case .category: return "category"
        case .method: return "method"
        }
    }
}

// MARK: - 紧凑表单行
/// 记一笔页的 Form 行统一收紧上下内边距，让整张表单（含底部的保存按钮）
/// 能落在底栏之上完整显示，不必滚动到底才看得见「保存」。
private extension View {
    func compactRow() -> some View {
        listRowInsets(EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16))
    }
}

// MARK: - 选择入口按钮（记一笔页与编辑记录页共用）
/// 表单里的一行入口：显示当前选中项与可选项目数，点按弹出居中选择器。
struct PickerEntryButton: View {
    let title: String
    let count: Int
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .foregroundColor(.accentColor)
                    .frame(width: 22)
                Text(title.isEmpty ? "点按选择" : title)
                    .foregroundColor(title.isEmpty ? .secondary : .primary)
                Spacer()
                Text("\(count) 项")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Image(systemName: "chevron.right")
                    .foregroundColor(.secondary)
                    .imageScale(.small)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(.systemGray6))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 弹窗动效规格（记一笔页与编辑页共用）
/// 依据 Apple 动效约定：
/// - 静止出现的卡片由「弹簧」驱动，而不是固定时长的 easeInOut；
/// - 阻尼比接近 1.0（临界阻尼），因为菜单／弹窗淡入时过冲是错的，
///   只有手势带动量的场景才该 bounce；
/// - 打开慢、关闭快，节奏与系统 Sheet（约 400ms / 300ms）一致。
enum PickerMotion {
    /// 打开：平滑减速、几乎无回弹，带一点「浮起」的重量感。
    static let appear: Animation = .spring(response: 0.38, dampingFraction: 0.92)
    /// 关闭：更干脆，完全临界阻尼。
    static let disappear: Animation = .spring(response: 0.26, dampingFraction: 1.0)
}

extension AnyTransition {
    /// 卡片浮现：从 0.92 倍放大到 1 并淡入。
    /// 幅度刻意克制 —— 系统 alert／卡片只做很小的缩放，幅度一大就「弹」了。
    /// 移除时缩到 0.96 并淡出，不做位移，避免与居中布局冲突。
    static var cardAppear: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.92)),
            removal: .opacity.combined(with: .scale(scale: 0.96))
        )
    }
}

/// 全屏遮罩：独立成一层，只淡入淡出。
/// 遮罩一旦跟着卡片缩放，屏幕四边会露出未被压暗的区域，就是先前录屏里那一下「闪屏」。
/// 记一笔页与编辑页共用，因此不能用 private（Swift 的 private 是文件级作用域）。
struct PickerDimming: View {
    let onTap: () -> Void

    var body: some View {
        Color.black.opacity(0.38)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .transition(.opacity)
    }
}

// MARK: - 居中选择弹窗（卡片本体）
/// 只负责卡片内容；遮罩由外层的 PickerDimming 单独承担。
/// 两者平级插入才能各自 transition，避免相互干扰。
/// 卡片内是纯文字平铺选项、搜索框，以及一个可现场输入自定义项目的区域。
struct CenteredPickerDialog: View {
    let title: String
    let options: [PickerOption]
    @Binding var selected: String
    let onClose: () -> Void

    @State private var query = ""
    @State private var customName = ""
    @Environment(\.colorScheme) private var colorScheme

    /// 卡片底色刻意不用 Material。
    /// iOS 15 下 .regularMaterial 参与 opacity/scale 过渡时，中间帧会先渲染成
    /// 一层能看穿背后表单的毛玻璃，视觉上就是「闪一下屏」；同时 Material 的
    /// vibrancy 会把 systemGray6 这类语义灰在浅色下抬成接近背景色，
    /// 于是选项按钮底色「消失」，深色下却正常。改用明确的动态色，两种外观都稳定。
    private var cardFill: Color {
        colorScheme == .dark
            ? Color(red: 0.11, green: 0.11, blue: 0.12)
            : .white
    }

    /// 选项、搜索框、关闭按钮的统一底色：绝对 RGB，不依赖语义色解析。
    /// 浅色 #E5E5EA 压在白卡片上、深色 #2C2C2E 压在深灰卡片上，两端都有可见对比。
    private var chipFill: Color {
        colorScheme == .dark
            ? Color(red: 0.17, green: 0.17, blue: 0.18)
            : Color(red: 0.90, green: 0.90, blue: 0.92)
    }

    /// 极淡描边：即使底色与卡片很接近，按钮边界也不会「看不见」。
    private var chipStroke: Color { Color.primary.opacity(0.07) }
    private var cardStroke: Color { Color.primary.opacity(0.10) }

    private var filtered: [PickerOption] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return options }
        return options.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 82), spacing: 8)]
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            searchField
            Divider()
            optionsGrid
            Divider()
            customSection
        }
        .frame(maxWidth: 420)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(cardStroke, lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        // 阴影调柔：更接近系统卡片的漫反射，减少「贴上去」的硬边感。
        .shadow(color: Color.black.opacity(0.14), radius: 28, x: 0, y: 8)
        .padding(.horizontal, 24)
        .transition(.cardAppear)
    }

    private var header: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(chipFill))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
                .imageScale(.small)
            TextField("搜索项目", text: $query)
                .textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                        .imageScale(.small)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(chipFill)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private var optionsGrid: some View {
        ScrollView {
            if filtered.isEmpty {
                VStack(spacing: 7) {
                    Text(query.isEmpty ? "还没有可选项目" : "没有匹配的项目")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text(query.isEmpty
                         ? "可在下方输入自定义名称，或到「设置」里添加。"
                         : "换个关键词，或在下方直接输入新名称。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(filtered, id: \.name) { option in
                        Button {
                            selected = option.name
                            onClose()
                        } label: {
                            Text(option.name)
                                .font(.subheadline)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(selected == option.name
                                              ? Color.accentColor.opacity(0.16)
                                              : chipFill)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(selected == option.name
                                                ? Color.accentColor
                                                : chipStroke,
                                                lineWidth: selected == option.name ? 1.5 : 0.5)
                                )
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(selected == option.name ? .accentColor : .primary)
                    }
                }
                .padding(16)
            }
        }
        .frame(maxHeight: 250)
    }

    private var customSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("自定义项目")
                .font(.caption)
                .foregroundColor(.secondary)
            HStack(spacing: 8) {
                TextField("输入新名称", text: $customName)
                    .textFieldStyle(.roundedBorder)
                Button {
                    useCustom()
                } label: {
                    Text("选用").fontWeight(.medium)
                }
                .buttonStyle(.borderedProminent)
                .disabled(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text("保存这笔账单后，新项目会自动留在对应分组里。")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(16)
    }

    private func useCustom() {
        let trimmed = customName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        selected = trimmed
        onClose()
    }
}

// MARK: - 记一笔
struct AddRecordView: View {
    @EnvironmentObject var store: DataStore

    /// 由 ContentView 传入：小组件跳转时递增，用于自动聚焦金额。
    let focusToken: Int
    /// 外部入口（ledger://add?...）带来的预填草稿；nil 表示没有外部参数。
    var draft: ShortcutDraft? = nil
    var draftToken: Int = 0
    @State private var appliedDraftToken = 0

    /// 表单草稿用 SceneStorage 而不是普通 @State。
    /// iOS 15 下键盘弹出 / TabView 重排会重建视图层级，@State 可能被重置成初始值，
    /// 于是刚选好的支出项目会被 setupDefaults() 重新填成列表第一项 —— 就是「自己跳到别的项」。
    /// SceneStorage 由系统在场景级保存，视图重建后自动恢复，不随 @State 一起被重置。
    @SceneStorage("ledger.add.type") private var typeRaw: String = RecordType.expense.rawValue
    @SceneStorage("ledger.add.category") private var categoryName: String = ""
    /// 支出与收入各记一个渠道草稿：切到「收入」不会把刚选好的支付方式顶掉，切回来也还在。
    @SceneStorage("ledger.add.payment") private var paymentName: String = ""
    @SceneStorage("ledger.add.receipt") private var receiptName: String = ""

    @State private var amountText = ""
    @State private var date = Date()
    @State private var note = ""
    @State private var showSaved = false
    @State private var savedMessage = ""
    @State private var activePicker: PickerKind?
    /// 系统「减弱动态效果」开启时不播弹簧，符合无障碍约定。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @FocusState private var amountFocused: Bool

    private var type: RecordType { RecordType(rawValue: typeRaw) ?? .expense }

    /// 只在真正切换收支类型时才把项目换成新类型的第一项；
    /// 相同值直接忽略，避免 Picker 在视图重建时重新绑定 selection 造成误触发。
    /// 渠道草稿不做重置：两种类型各自记着自己的选择。
    private var typeBinding: Binding<RecordType> {
        Binding(
            get: { RecordType(rawValue: typeRaw) ?? .expense },
            set: { newType in
                guard newType != type else { return }
                typeRaw = newType.rawValue
                categoryName = store.categories.first { $0.type == newType }?.name ?? ""
            }
        )
    }

    private var availableCategories: [Category] {
        store.categories.filter { $0.type == type }
    }

    private var amount: Double {
        Double(amountText.trimmingCharacters(in: .whitespaces)) ?? 0
    }

    // MARK: 渠道（支付方式 / 收款方式）
    private var methodTitle: String { type.methodGroup.title }

    private var methodName: String { type == .expense ? paymentName : receiptName }

    /// 选择弹窗统一绑到当前类型的那一份草稿，避免两个 SceneStorage 互相覆盖。
    private var methodBinding: Binding<String> {
        Binding(
            get: { type == .expense ? paymentName : receiptName },
            set: { newValue in
                if type == .expense { paymentName = newValue } else { receiptName = newValue }
            }
        )
    }

    private var availableMethods: [PaymentMethod] {
        store.methodList(type.methodGroup)
    }

    private var categoryOptions: [PickerOption] {
        PickerOption.list(from: availableCategories.map { $0.name }, current: categoryName)
    }

    private var methodOptions: [PickerOption] {
        PickerOption.list(from: availableMethods.map { $0.name }, current: methodName)
    }

    private var canSave: Bool {
        amount > 0 && !categoryName.isEmpty && !methodName.isEmpty
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("类型")) {
                    Picker("类型", selection: typeBinding) {
                        ForEach(RecordType.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    .compactRow()
                }

                Section(header: Text(type == .expense ? "支出项目" : "收入项目")) {
                    PickerEntryButton(title: categoryName,
                                      count: availableCategories.count,
                                      systemImage: "square.grid.2x2") {
                        openPicker(.category)
                    }
                    .compactRow()
                }

                Section(header: Text("金额")) {
                    HStack {
                        Text("¥")
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .focused($amountFocused)
                    }
                    .compactRow()
                }

                Section(header: Text(methodTitle)) {
                    PickerEntryButton(title: methodName,
                                      count: availableMethods.count,
                                      systemImage: type.methodGroup.systemImage) {
                        openPicker(.method)
                    }
                    .compactRow()
                }

                Section(header: Text("日期时间")) {
                    DatePicker("日期时间", selection: $date,
                               displayedComponents: [.date, .hourAndMinute])
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                        .compactRow()
                }

                Section(header: Text("备注")) {
                    TextField("说点什么…", text: $note)
                        .compactRow()
                }

                Section {
                    Button(action: save) {
                        HStack {
                            Spacer()
                            Text("保存").fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(!canSave)
                    .compactRow()
                }
            }
            // 行最小高度 44 → 36，配合上面的紧凑内边距把整张表单压进一屏，
            // 保存按钮不再被推到底栏之下。iOS 15 无 listSectionSpacing，用这个环境值最稳。
            .environment(\.defaultMinListRowHeight, 36)
            .dismissKeyboardOnTap()
            .navigationTitle("记一笔")
            .onAppear {
                setupDefaults()
                applyDraftIfNeeded()
                if focusToken > 0 { amountFocused = true }
            }
            .onChange(of: focusToken) { _ in amountFocused = true }
            .onChange(of: draftToken) { _ in applyDraftIfNeeded() }
            .alert(isPresented: $showSaved) {
                Alert(title: Text("已保存"),
                      message: Text(savedMessage),
                      dismissButton: .default(Text("好")))
            }
        }
        .overlay(pickerOverlay)
    }

    /// 半透明居中选择弹窗，挂在页面层，不受键盘收起手势干扰。
    /// 遮罩与卡片是平级的两层，各自 transition：遮罩只淡入淡出，卡片才做缩放浮现。
    private var pickerOverlay: some View {
        ZStack {
            if activePicker != nil {
                PickerDimming(onTap: { closePicker() })
            }
            if let kind = activePicker {
                switch kind {
                case .category:
                    CenteredPickerDialog(
                        title: type == .expense ? "选择支出项目" : "选择收入项目",
                        options: categoryOptions,
                        selected: $categoryName,
                        onClose: { closePicker() }
                    )
                case .method:
                    CenteredPickerDialog(
                        title: "选择\(methodTitle)",
                        options: methodOptions,
                        selected: methodBinding,
                        onClose: { closePicker() }
                    )
                }
            }
        }
    }

    /// 转场必须由 state 变更处的 withAnimation 显式驱动。
    /// 旧的隐式 .animation(_:value:) 会把整个 ZStack 一起插值，遮罩也被缩放，
    /// 而且固定时长的 easeInOut 让卡片「啪」地贴上去，缺少系统卡片的减速感。
    private func openPicker(_ kind: PickerKind) {
        let anim: Animation? = reduceMotion ? nil : PickerMotion.appear
        withAnimation(anim) { activePicker = kind }
    }

    private func closePicker() {
        let anim: Animation? = reduceMotion ? nil : PickerMotion.disappear
        withAnimation(anim) { activePicker = nil }
    }

    /// URL Scheme 参数只做「预填」，不直接落库：用户还能在页面上确认/修改后点保存。
    /// 后台静默写入是 App Intents 那条主路径的职责，两条入口不重复记账。
    private func applyDraftIfNeeded() {
        guard draftToken > 0, appliedDraftToken != draftToken, let draft else { return }
        appliedDraftToken = draftToken
        // 直接赋值 typeRaw，不走 typeBinding 的 setter，避免把项目重置成第一项。
        typeRaw = draft.type.rawValue
        if let c = draft.categoryName?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty {
            categoryName = c
        }
        if let m = draft.methodName?.trimmingCharacters(in: .whitespacesAndNewlines), !m.isEmpty {
            if draft.type == .expense { paymentName = m } else { receiptName = m }
        }
        amountText = draft.amount.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", draft.amount)
            : String(format: "%.2f", draft.amount)
        note = draft.note
        date = draft.date ?? Date()
    }

    private func setupDefaults() {
        if categoryName.isEmpty {
            categoryName = availableCategories.first?.name ?? ""
        }
        if paymentName.isEmpty {
            paymentName = store.methodList(.payment).first?.name ?? ""
        }
        if receiptName.isEmpty {
            receiptName = store.methodList(.receipt).first?.name ?? ""
        }
    }

    private func save() {
        guard canSave else { return }
        // 弹窗里现场输入的自定义项目，随这笔账单一起落库到对应分组；
        // 取消记账不会留下孤立项目，已存在的同名项目也会自动跳过。
        store.absorbCustomSelections(categoryName: categoryName, type: type,
                                     methodName: methodName)
        let record = Transaction(
            type: type,
            categoryName: categoryName,
            amount: amount,
            paymentMethodName: methodName,
            date: date,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        store.addRecord(record)
        savedMessage = "\(type.rawValue) \(Money.string(amount)) 已记入「\(categoryName)」"
        showSaved = true
        amountText = ""
        note = ""
        date = Date()
        // 连续记账：项目和当前类型的渠道选择保留，键盘直接回到金额
        amountFocused = true
    }
}
