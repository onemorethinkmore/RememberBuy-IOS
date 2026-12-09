import SwiftUI

/// v70 店舖價格牌形狀（由 Android v54.24 移植，Wong 核准 demo）：
/// 橫向價格牌，左邊尖、右邊直，冇白圓點，角少少圓。
/// 尖嘴闊度 = 高度 × 0.55，圓角約高度 × 0.2（上限 6pt）。
struct PriceTagShape: Shape {
    func path(in rect: CGRect) -> Path {
        let height = rect.height
        let tipWidth = height * 0.55
        let radius = min(6, height * 0.2)
        let midY = rect.midY
        var path = Path()
        // 左尖
        path.move(to: CGPoint(x: rect.minX, y: midY))
        // 尖嘴上斜邊去到牌身左上角（圓角過渡）
        path.addLine(to: CGPoint(x: rect.minX + tipWidth, y: rect.minY + radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + tipWidth + radius, y: rect.minY),
            control: CGPoint(x: rect.minX + tipWidth, y: rect.minY)
        )
        // 牌身上邊同右上角
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + radius),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        // 右邊直邊同右下角
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        // 牌身下邊同左下角
        path.addLine(to: CGPoint(x: rect.minX + tipWidth + radius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + tipWidth, y: rect.maxY - radius),
            control: CGPoint(x: rect.minX + tipWidth, y: rect.maxY)
        )
        path.closeSubpath()
        return path
    }
}

/// 店舖價格牌徽章：白字粗體置中喺牌身，所有店舖字體大細一樣
/// （長名靠緊湊 padding 處理，唔縮字、唔省略）。
struct StoreTagBadge: View {
    let name: String
    let color: Color
    var height: CGFloat = 28
    var fontSize: CGFloat = 14
    var isSelected: Bool = false
    var opacity: Double = 1

    var body: some View {
        Text(name)
            .font(.system(size: fontSize, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            // 牌身置中：左邊預留尖嘴闊度，右邊緊湊 padding
            .padding(.leading, height * 0.55 + 5)
            .padding(.trailing, 8)
            .frame(height: height)
            .background(color.opacity(opacity), in: PriceTagShape())
            .overlay(
                PriceTagShape().stroke(.white, lineWidth: isSelected ? 2.5 : 0)
            )
    }
}
