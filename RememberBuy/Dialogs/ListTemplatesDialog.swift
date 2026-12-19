import SwiftUI

/// v95 Stage C 清單範本（由 Android ListTemplatesDialog.kt + v54.65/v54.66 移植）：
/// 預設範本可編輯（覆寫存本機，可還原預設）；自訂範本可刪除；
/// 目前清單未買商品可儲存做範本（儲存掣喺 StandardNavDialog footer，
/// 同右邊灰色「關閉」同一行，同 Android v54.66 一致）。
/// 加入範本時先揀目標清單，已經喺清單（未買）嘅商品自動跳過。
/// 範本資料／儲存由 StageCFeatures.swift 提供（ListTemplate 等）。
struct ListTemplatesDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    /// 開「管理清單」俾用戶新增清單；唔閂範本頁，管理頁疊喺上面，
    /// 返嚟時 vm.lists 已更新（見 onChange 處理新清單自動選中）。
    let onManageLists: () -> Void
    let onDismiss: () -> Void

    @State private var customTemplates: [ListTemplate] = ListTemplateStore.loadCustom()
    @State private var presetOverrides: [ListTemplate] = ListTemplateStore.loadPresetOverrides()
    @State private var newTemplateName: String = ""
    @State private var statusMessage: String? = nil
    @State private var statusIsError: Bool = false
    /// 揀緊加入邊個清單嘅範本（nil = 範本列表主畫面）
    @State private var applyingTemplate: ListTemplate? = nil
    @State private var targetListId: String? = nil
    @State private var deletingTemplate: ListTemplate? = nil
    @State private var editingPreset: ListTemplate? = nil

    /// 預設範本套用用戶覆寫之後嘅有效版本
    private var effectivePresets: [ListTemplate] {
        PresetTemplateOverrides.merge(presets: ListTemplatePresets.all, overrides: presetOverrides)
    }

    var body: some View {
        StandardNavDialog(
            title: l10n.text("清單範本", "List Templates"),
            systemImage: "bookmark.fill",
            accentColor: RBColor.emeraldSolid,
            onDismiss: onDismiss
        ) {
            if let applying = applyingTemplate {
                applyingContent(applying)
            } else {
                mainContent
            }
        } footerActions: {
            // v54.66：儲存掣喺底部行，同「關閉」並排；揀清單緊就隱藏
            if applyingTemplate == nil {
                Button {
                    saveCurrentListAsTemplate()
                } label: {
                    Text(l10n.text("儲存", "Save"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 40)
                        .background(RBColor.emeraldSolid, in: Capsule())
                }
            }
        }
        .sheet(item: $editingPreset) { preset in
            PresetTemplateEditorView(
                preset: preset,
                hasOverride: presetOverrides.contains { $0.id == preset.id },
                onSave: { items in
                    var override = preset
                    override.items = items
                    ListTemplateStore.savePresetOverride(override)
                    presetOverrides = ListTemplateStore.loadPresetOverrides()
                    editingPreset = nil
                    setStatus(templateUpdatedMessage(preset.name), isError: false)
                },
                onReset: {
                    ListTemplateStore.clearPresetOverride(presetId: preset.id)
                    presetOverrides = ListTemplateStore.loadPresetOverrides()
                    editingPreset = nil
                    setStatus(templateRestoredMessage(preset.name), isError: false)
                },
                onDismiss: { editingPreset = nil }
            )
            .environment(l10n)
        }
        .alert(
            l10n.text("刪除", "Delete"),
            isPresented: Binding(
                get: { deletingTemplate != nil },
                set: { if !$0 { deletingTemplate = nil } }
            )
        ) {
            Button(l10n.text("刪除", "Delete"), role: .destructive) {
                if let template = deletingTemplate {
                    deleteCustomTemplate(template)
                }
                deletingTemplate = nil
            }
            Button(l10n.text("關閉", "Close"), role: .cancel) {
                deletingTemplate = nil
            }
        } message: {
            Text(deleteConfirmMessage(deletingTemplate?.name ?? ""))
        }
        .onChange(of: vm.lists.count) { oldCount, newCount in
            // 由「管理清單」新增清單返嚟：新清單會變成目前清單，自動選中佢；
            // 目標失效／未揀就揀返目前清單（或第一個）。
            if newCount > oldCount,
               let activeId = vm.activeList?.id,
               vm.lists.contains(where: { $0.id == activeId }) {
                targetListId = activeId
            } else if targetListId == nil || !vm.lists.contains(where: { $0.id == targetListId }) {
                targetListId = defaultTargetListId()
            }
        }
    }

    // MARK: - 主畫面（範本列表 + 儲存目前清單）

    @ViewBuilder
    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l10n.text(
                "揀一個範本，一撳就將常用商品加入清單；已經喺清單嘅商品會自動跳過。",
                "Pick a template to add common items in one tap. Items already in the list are skipped."
            ))
            .font(.system(size: 15))
            .foregroundStyle(RBColor.warmSandSubtext)

            if let status = statusMessage {
                statusBanner(status)
            }

            sectionHeader(l10n.text("預設範本", "Preset templates"))
            ForEach(effectivePresets) { template in
                presetRow(template)
            }

            sectionHeader(l10n.text("我的範本", "My templates"))
            if customTemplates.isEmpty {
                Text(l10n.text(
                    "暫時未有自訂範本，將目前清單儲存做範本啦。",
                    "No custom templates yet. Save your current list as one below."
                ))
                .font(.system(size: 15))
                .foregroundStyle(RBColor.warmSandSubtext)
            } else {
                ForEach(customTemplates) { template in
                    customRow(template)
                }
            }

            Divider().overlay(RBColor.darkWarmBorder)

            Text(saveCurrentLabel)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
            TextField(
                l10n.text("範本名稱（最多 30 字）", "Template name (max 30 characters)"),
                text: $newTemplateName
            )
            .font(.system(size: 16))
            .foregroundStyle(RBColor.warmIvoryText)
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(RBColor.darkWarmBorder, lineWidth: 1)
            )
            .onChange(of: newTemplateName) { _, newValue in
                if newValue.count > 30 {
                    newTemplateName = String(newValue.prefix(30))
                }
            }
            Text(l10n.text(
                "只會儲存目前清單未買嘅商品。填好名稱之後，撳底部「儲存」。",
                "Only unpurchased items in the current list are saved. Enter a name, then tap Save below."
            ))
            .font(.system(size: 13))
            .foregroundStyle(RBColor.warmSandSubtext)
        }
    }

    private var saveCurrentLabel: String {
        if let current = vm.activeList {
            if l10n.language == .en {
                return "Save current list \"" + current.name + "\" as a template"
            }
            return "將目前清單「" + current.name + "」儲存做範本"
        }
        return l10n.text("將目前清單儲存做範本", "Save current list as a template")
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(RBColor.warmIvoryText)
    }

    private func statusBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: statusIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(statusIsError ? RBColor.crimsonSolid : RBColor.emeraldSolid)
            Text(message)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(RBColor.warmIvoryText)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(RBColor.darkWarmBorder, lineWidth: 1)
        )
    }

    private func presetRow(_ template: ListTemplate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(template.name)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                    Text(templateSubtitle(template))
                        .font(.system(size: 14))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
                Spacer()
                Button {
                    editingPreset = template
                } label: {
                    Text(l10n.text("編輯", "Edit"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(RBColor.oceanBlueSolid)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(RBColor.darkCardSurface, in: Capsule())
                        .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
                }
            }
            HStack {
                Spacer()
                applyButton(template)
            }
        }
        .padding(14)
        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(RBColor.darkWarmBorder, lineWidth: 1)
        )
    }

    private func customRow(_ template: ListTemplate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(template.name)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                    Text(templateSubtitle(template))
                        .font(.system(size: 14))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
                Spacer()
                Button {
                    deletingTemplate = template
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.crimsonSolid)
                        .frame(width: 38, height: 34)
                        .background(RBColor.darkCardSurface, in: Capsule())
                        .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
                }
            }
            HStack {
                Spacer()
                applyButton(template)
            }
        }
        .padding(14)
        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(RBColor.darkWarmBorder, lineWidth: 1)
        )
    }

    private func applyButton(_ template: ListTemplate) -> some View {
        Button {
            beginApply(template)
        } label: {
            Text(l10n.text("加入清單", "Add to list"))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(minHeight: 36)
                .background(RBColor.emeraldSolid, in: Capsule())
        }
    }

    /// 「N 項商品 · 首四個名稱…」
    private func templateSubtitle(_ template: ListTemplate) -> String {
        let countText: String
        if l10n.language == .en {
            countText = String(template.items.count) + " items"
        } else {
            countText = String(template.items.count) + " 項商品"
        }
        let separator = l10n.language == .en ? ", " : "、"
        let previewNames = template.items.prefix(4).map { $0.name }.joined(separator: separator)
        if previewNames.isEmpty {
            return countText
        }
        var result = countText + " · " + previewNames
        if template.items.count > 4 {
            result += "…"
        }
        return result
    }

    // MARK: - 揀目標清單

    @ViewBuilder
    private func applyingContent(_ template: ListTemplate) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(applyTitle(template.name))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
            Text(l10n.text(
                "已經喺嗰個清單（未買）嘅商品會自動跳過，唔會重複加入。",
                "Items already in that list (unpurchased) are skipped automatically."
            ))
            .font(.system(size: 14))
            .foregroundStyle(RBColor.warmSandSubtext)

            if vm.lists.isEmpty {
                Text(l10n.text(
                    "暫時未有清單，請先新增一個清單。",
                    "No lists yet. Create a list first."
                ))
                .font(.system(size: 15))
                .foregroundStyle(RBColor.warmSandSubtext)
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(vm.lists) { list in
                        listChip(list)
                    }
                }
            }

            Button {
                onManageLists()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                    Text(l10n.text("新增清單", "New List"))
                        .font(.system(size: 15, weight: .bold))
                }
                .foregroundStyle(RBColor.oceanBlueSolid)
                .padding(.horizontal, 16)
                .frame(minHeight: 38)
                .background(RBColor.darkCardElevated, in: Capsule())
                .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
            }

            HStack(spacing: 12) {
                Spacer()
                Button {
                    applyingTemplate = nil
                } label: {
                    Text(l10n.text("關閉", "Close"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.onCloseCancelButton)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 40)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                Button {
                    confirmApply()
                } label: {
                    Text(l10n.text("加入清單", "Add to list"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 40)
                        .background(RBColor.emeraldSolid, in: Capsule())
                }
                .disabled(targetListId == nil)
                .opacity(targetListId == nil ? 0.5 : 1)
            }
        }
    }

    private func listChip(_ list: ShoppingList) -> some View {
        let selected = list.id != nil && list.id == targetListId
        return Button {
            if let listId = list.id {
                targetListId = listId
            }
        } label: {
            Text(list.name)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(selected ? Color.white : RBColor.warmIvoryText)
                .padding(.horizontal, 16)
                .frame(minHeight: 38)
                .background(
                    selected ? RBColor.emeraldSolid : RBColor.darkCardElevated,
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(
                        selected ? RBColor.emeraldSolid : RBColor.darkWarmBorder,
                        lineWidth: 1
                    )
                )
        }
    }

    private func applyTitle(_ templateName: String) -> String {
        if l10n.language == .en {
            return templateName + " · Add to which list?"
        }
        return templateName + " · 加入邊個清單？"
    }

    // MARK: - 動作

    private func defaultTargetListId() -> String? {
        if let active = vm.activeList, let activeId = active.id {
            return activeId
        }
        return vm.lists.first?.id
    }

    private func beginApply(_ template: ListTemplate) {
        applyingTemplate = template
        targetListId = defaultTargetListId()
        statusMessage = nil
    }

    private func confirmApply() {
        guard let template = applyingTemplate, let targetId = targetListId else {
            return
        }
        let targetName = vm.lists.first(where: { $0.id == targetId })?.name ?? ""
        let existingNames = vm.items
            .filter { $0.listId == targetId && !$0.isPurchased }
            .map { $0.name }
        let plan = TemplateApplyPlanner.plan(
            templateItems: template.items,
            existingUnpurchasedNames: existingNames
        )
        for item in plan.toAdd {
            vm.addItem(
                name: item.name,
                category: item.category,
                quantity: item.quantity,
                unit: item.unit,
                price: nil,
                notes: nil,
                storeName: nil,
                targetListIds: [targetId]
            )
        }
        applyingTemplate = nil
        setStatus(
            appliedMessage(added: plan.toAdd.count, skipped: plan.skippedCount, listName: targetName),
            isError: false
        )
    }

    private func saveCurrentListAsTemplate() {
        let name = newTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            setStatus(
                l10n.text("請先輸入範本名稱。", "Please enter a template name first."),
                isError: true
            )
            return
        }
        guard let current = vm.activeList, let currentId = current.id else {
            setStatus(
                l10n.text("暫時未有清單，冇得儲存範本。", "No list yet, so there is nothing to save."),
                isError: true
            )
            return
        }
        let unpurchased = vm.items.filter { $0.listId == currentId && !$0.isPurchased }
        if unpurchased.isEmpty {
            setStatus(
                l10n.text(
                    "目前清單冇未買嘅商品，冇得儲存做範本。",
                    "The current list has no unpurchased items to save as a template."
                ),
                isError: true
            )
            return
        }
        let templateItems = unpurchased.map { item in
            TemplateItem(
                id: UUID().uuidString,
                name: item.name,
                category: item.category,
                quantity: max(1, item.quantity),
                unit: unitOrDefault(item.unit)
            )
        }
        let template = ListTemplate(
            id: UUID().uuidString,
            name: name,
            items: templateItems,
            isPreset: false
        )
        customTemplates.append(template)
        ListTemplateStore.saveCustom(customTemplates)
        newTemplateName = ""
        setStatus(templateSavedMessage(name), isError: false)
    }

    private func deleteCustomTemplate(_ template: ListTemplate) {
        customTemplates.removeAll { $0.id == template.id }
        ListTemplateStore.saveCustom(customTemplates)
        setStatus(templateDeletedMessage(template.name), isError: false)
    }

    private func unitOrDefault(_ unit: String?) -> String {
        let trimmed = (unit ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "個" : trimmed
    }

    private func setStatus(_ message: String, isError: Bool) {
        statusMessage = message
        statusIsError = isError
    }

    // MARK: - 訊息文字

    private func appliedMessage(added: Int, skipped: Int, listName: String) -> String {
        if l10n.language == .en {
            var message = "Added " + String(added) + " items to \"" + listName + "\""
            if skipped > 0 {
                message += " (" + String(skipped) + " already in the list)"
            }
            return message
        }
        var message = "已加入 " + String(added) + " 項去「" + listName + "」"
        if skipped > 0 {
            message += "（" + String(skipped) + " 項已經喺清單）"
        }
        return message
    }

    private func templateSavedMessage(_ name: String) -> String {
        if l10n.language == .en {
            return "Template \"" + name + "\" saved."
        }
        return "範本「" + name + "」已儲存。"
    }

    private func templateUpdatedMessage(_ name: String) -> String {
        if l10n.language == .en {
            return "Template \"" + name + "\" updated."
        }
        return "範本「" + name + "」已更新。"
    }

    private func templateRestoredMessage(_ name: String) -> String {
        if l10n.language == .en {
            return "Template \"" + name + "\" restored to the original."
        }
        return "範本「" + name + "」已還原預設。"
    }

    private func templateDeletedMessage(_ name: String) -> String {
        if l10n.language == .en {
            return "Template \"" + name + "\" deleted."
        }
        return "範本「" + name + "」已刪除。"
    }

    private func deleteConfirmMessage(_ name: String) -> String {
        if l10n.language == .en {
            return "Delete template \"" + name + "\"?"
        }
        return "確定刪除範本「" + name + "」？"
    }
}

// MARK: - 預設範本編輯器

/// 編輯預設範本內容（sheet）：改名／數量／單位／分類、刪行、加商品；
/// 儲存前 sanitize，至少保留一項有名稱嘅商品；有覆寫時可還原預設。
/// 底部行：還原預設（左）… 灰色「關閉」緊貼綠色「儲存」（右），同 Android 一致。
private struct PresetTemplateEditorView: View {
    @Environment(LocalizationManager.self) private var l10n
    let preset: ListTemplate
    let hasOverride: Bool
    /// 傳回已 sanitize 嘅商品（保證非空）
    let onSave: ([TemplateItem]) -> Void
    let onReset: () -> Void
    let onDismiss: () -> Void

    @State private var editableItems: [TemplateItem]
    @State private var errorMessage: String? = nil

    init(
        preset: ListTemplate,
        hasOverride: Bool,
        onSave: @escaping ([TemplateItem]) -> Void,
        onReset: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.preset = preset
        self.hasOverride = hasOverride
        self.onSave = onSave
        self.onReset = onReset
        self.onDismiss = onDismiss
        // Stepper 範圍 1...999，先夾好數量避免超出範圍
        _editableItems = State(initialValue: preset.items.map { item in
            TemplateItem(
                id: item.id,
                name: item.name,
                category: item.category,
                quantity: max(1, min(999, item.quantity)),
                unit: item.unit
            )
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(editorTitle)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 12)

            Divider().overlay(RBColor.darkWarmBorder)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach($editableItems) { $item in
                        editorRow($item)
                    }

                    Button {
                        editableItems.append(TemplateItem(
                            id: UUID().uuidString,
                            name: "",
                            category: "其他",
                            quantity: 1,
                            unit: "個"
                        ))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .bold))
                            Text(l10n.text("新增商品", "Add item"))
                                .font(.system(size: 15, weight: .bold))
                        }
                        .foregroundStyle(RBColor.oceanBlueSolid)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(RBColor.darkWarmBorder, lineWidth: 1)
                        )
                    }

                    if let error = errorMessage {
                        Text(error)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(RBColor.crimsonSolid)
                    }
                }
                .padding(18)
            }

            Divider().overlay(RBColor.darkWarmBorder)

            HStack(spacing: 12) {
                if hasOverride {
                    Button {
                        onReset()
                    } label: {
                        Text(l10n.text("還原預設", "Restore Original"))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(RBColor.crimsonSolid)
                    }
                }
                Spacer()
                Button {
                    onDismiss()
                } label: {
                    Text(l10n.text("關閉", "Close"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.onCloseCancelButton)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 40)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                Button {
                    save()
                } label: {
                    Text(l10n.text("儲存", "Save"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 40)
                        .background(RBColor.emeraldSolid, in: Capsule())
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(RBColor.darkCardElevated.opacity(0.6))
        }
        .background(RBColor.darkCardSurface)
    }

    private var editorTitle: String {
        if l10n.language == .en {
            return "Edit template: " + preset.name
        }
        return "編輯範本：" + preset.name
    }

    private func editorRow(_ item: Binding<TemplateItem>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                editorField(
                    label: l10n.text("商品名稱", "Item name"),
                    placeholder: l10n.text("商品名稱", "Item name"),
                    text: item.name
                )
                Button {
                    let rowId = item.wrappedValue.id
                    editableItems.removeAll { $0.id == rowId }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.crimsonSolid)
                        .frame(width: 40, height: 40)
                        .background(RBColor.darkCardSurface, in: Circle())
                        .overlay(Circle().stroke(RBColor.darkWarmBorder, lineWidth: 1))
                }
                .padding(.top, 18)
            }
            HStack(alignment: .top, spacing: 10) {
                editorField(
                    label: l10n.text("分類", "Category"),
                    placeholder: l10n.text("分類", "Category"),
                    text: item.category
                )
                editorField(
                    label: l10n.text("單位", "Unit"),
                    placeholder: l10n.text("單位", "Unit"),
                    text: item.unit
                )
            }
            HStack(spacing: 10) {
                Text(l10n.text("數量", "Quantity"))
                    .font(.system(size: 15))
                    .foregroundStyle(RBColor.warmSandSubtext)
                Spacer()
                Stepper(value: item.quantity, in: 1...999) {
                    Text(String(item.wrappedValue.quantity))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .monospacedDigit()
                }
                .frame(maxWidth: 170)
            }
        }
        .padding(14)
        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(RBColor.darkWarmBorder, lineWidth: 1)
        )
    }

    private func editorField(label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(RBColor.warmSandSubtext)
            TextField(placeholder, text: text)
                .font(.system(size: 16))
                .foregroundStyle(RBColor.warmIvoryText)
                .padding(.horizontal, 12)
                .frame(minHeight: 42)
                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(RBColor.darkWarmBorder, lineWidth: 1)
                )
        }
    }

    private func save() {
        let sanitized = PresetTemplateOverrides.sanitizeItems(editableItems)
        if sanitized.isEmpty {
            errorMessage = l10n.text(
                "至少保留一項有名稱嘅商品。",
                "Keep at least one item with a name."
            )
            return
        }
        errorMessage = nil
        onSave(sanitized)
    }
}
