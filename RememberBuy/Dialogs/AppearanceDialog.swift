import SwiftUI

/// v72 外觀設定：暗黑模式 + 自訂主色 (port Android v54.26)
/// 模式跟隨系統／淺色／暗黑；8 個主色色板，即揀即變，存本地。
struct AppearanceDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    private var theme: ThemeStore { ThemeStore.shared }

    var body: some View {
        StandardNavDialog(
            title: l10n.text("外觀設定", "Appearance"),
            // v94：標題 icon 閃爍圖＋珊瑚圓底（Android v54.52 對齊）
            systemImage: "sparkles",
            accentColor: RBColor.coralCTA,
            onDismiss: onDismiss
        ) {
            VStack(alignment: .leading, spacing: 20) {
                // 模式
                Text(l10n.text("顯示模式", "Display Mode"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)

                HStack(spacing: 8) {
                    modePill(.system, zh: "跟隨系統", en: "System")
                    modePill(.light, zh: "淺色", en: "Light")
                    modePill(.dark, zh: "暗黑", en: "Dark")
                }

                // 主色
                Text(l10n.text("主色", "Accent Colour"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
                    spacing: 14
                ) {
                    ForEach(ThemeStore.accentOptions, id: \.hex) { option in
                        accentSwatch(option)
                    }
                }

                // 即時預覽
                Text(l10n.text("預覽", "Preview"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)

                HStack(spacing: 10) {
                    Text(l10n.text("＋建立新清單", "+ New List"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(RBColor.coralCTA, in: Capsule())
                    Text(l10n.text("今日特價", "Today's Specials"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color(hex: "#F0441E"), in: Capsule())
                    Spacer()
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .background(RBColor.lightPinkTopBar, in: RoundedRectangle(cornerRadius: 16))

                Text(l10n.text(
                    "主色只會用喺主要按鈕同頂欄；百佳藍、惠康紅同分類顏色唔會變。",
                    "Accent applies to primary buttons and the top bar only; store and category colours stay unchanged."
                ))
                .font(.system(size: 13))
                .foregroundStyle(RBColor.warmSandSubtext)
            }
        }
    }

    private func modePill(_ mode: ThemeMode, zh: String, en: String) -> some View {
        let selected = theme.mode == mode
        return Button {
            theme.mode = mode
        } label: {
            Text(l10n.text(zh, en))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(selected ? .white : RBColor.warmIvoryText)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    selected ? RBColor.coralCTA : RBColor.darkCardElevated,
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(
                        selected ? Color.clear : RBColor.darkWarmBorder,
                        lineWidth: 1
                    )
                )
        }
        .buttonStyle(.plain)
    }

    private func accentSwatch(_ option: (nameZh: String, nameEn: String, hex: String)) -> some View {
        let selected = theme.accentHex == option.hex
        return Button {
            theme.accentHex = option.hex
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(Color(hex: option.hex))
                        .frame(width: 52, height: 52)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .overlay(
                    Circle().stroke(
                        selected ? RBColor.warmIvoryText : Color.clear,
                        lineWidth: 2.5
                    )
                    .padding(-4)
                )
                Text(l10n.text(option.nameZh, option.nameEn))
                    .font(.system(size: 13, weight: selected ? .bold : .medium))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}
