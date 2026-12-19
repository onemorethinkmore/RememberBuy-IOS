import SwiftUI

struct CloseCancelCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(RBColor.onCloseCancelButton)
            .padding(.horizontal, 22)
            .frame(minWidth: 48, minHeight: 48)
            .background(RBColor.closeCancelButtonBg, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct StandardNavDialog<Content: View, FooterActions: View>: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(LocalizationManager.self) private var l10n
    let title: String
    let systemImage: String
    let accentColor: Color
    let onDismiss: () -> Void
    /// v91：底部掣標籤（預設「關閉」；關鍵字特價／會員卡傳入「取消」，
    /// 同 Android v54.48 一致；其他用呢個對話框嘅頁唔改）。
    let dismissLabel: String?
    /// v93：標題 icon 用圓底（34pt，Android v54.51 關鍵字特價訂閱對齊）。
    /// v94：預設圓底（Android v54.52–v54.54 各對話框標題 icon 一律圓底對齊）。
    let circularTitleIcon: Bool
    /// v96：標題圓底直徑（預設 34pt；一鍵常備快捷用 44pt 對齊工具格，
    /// Android v54.65 對齊）。
    let titleIconDiameter: CGFloat
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footerActions: () -> FooterActions

    init(
        title: String,
        systemImage: String,
        accentColor: Color = RBColor.coralCTA,
        onDismiss: @escaping () -> Void,
        dismissLabel: String? = nil,
        circularTitleIcon: Bool = true,
        titleIconDiameter: CGFloat = 34,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footerActions: @escaping () -> FooterActions = { EmptyView() }
    ) {
        self.title = title
        self.systemImage = systemImage
        self.accentColor = accentColor
        self.onDismiss = onDismiss
        self.dismissLabel = dismissLabel
        self.circularTitleIcon = circularTitleIcon
        self.titleIconDiameter = titleIconDiameter
        self.content = content
        self.footerActions = footerActions
    }

    var body: some View {
        let isLandscape = verticalSizeClass == .compact

        GeometryReader { proxy in
            let dialogWidth = isLandscape
                ? min(proxy.size.width * 0.96, 980)
                : min(proxy.size.width * 0.95, 580)
            let dialogHeight = isLandscape
                ? proxy.size.height * 0.94
                : proxy.size.height * 0.90

            ZStack {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { onDismiss() }

                VStack(spacing: 0) {
                    // Header Row: Icon + Title + 34pt #4B5563 Circular X Button
                    HStack(spacing: 12) {
                        Image(systemName: systemImage)
                            .font(.system(size: circularTitleIcon ? titleIconDiameter / 2 : 21, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: circularTitleIcon ? titleIconDiameter : 36, height: circularTitleIcon ? titleIconDiameter : 36)
                            .background(accentColor, in: circularTitleIcon ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10, style: .continuous)))

                        Text(title)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .lineLimit(1)

                        Spacer()

                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(RBColor.onCloseCancelButton)
                                .frame(width: 34, height: 34)
                                .background(RBColor.closeCancelButtonBg, in: Circle())
                        }
                        .frame(minWidth: 48, minHeight: 48)
                        .accessibilityLabel(l10n.text("關閉", "Close"))
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)

                    Divider().overlay(RBColor.darkWarmBorder)

                    // Scrollable Body
                    ScrollView {
                        content()
                            .padding(18)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider().overlay(RBColor.darkWarmBorder)

                    // Footer Row with Mandatory #4B5563 Close Button
                    // (v91: dismissLabel 有值就用佢，否則「關閉」)
                    HStack(spacing: 12) {
                        footerActions()
                        Spacer()
                        Button(dismissLabel ?? l10n.text("關閉", "Close"), action: onDismiss)
                            .buttonStyle(CloseCancelCapsuleButtonStyle())
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(RBColor.darkCardElevated.opacity(0.6))
                }
                .frame(width: dialogWidth, height: dialogHeight)
                .background(RBColor.darkCardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(RBColor.darkWarmBorder, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.18), radius: 24, x: 0, y: 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.keyboard)
    }
}