import SwiftUI

/// v68 價錢走勢詳情（由 Android v54.20 移植）：3 個月走勢圖
/// （百佳藍線 #005EB8／惠康紅線 #E31837）、目前價格、加入追蹤按鈕。
/// 圖表只畫本地已記錄嘅價錢快照，絕對唔會補填假數據；歷史得
/// 0–1 個點時，圖表顯示現有數據並加註明話記錄累積緊。
struct PriceTrendDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    let watch: PriceWatch
    let points: [PriceHistoryPoint]
    let isAlreadyTracked: Bool
    var onAddWatch: () -> Void = {}
    var onViewDetails: () -> Void = {}
    /// v71 消委會歷史價回填狀態同操作
    var backfillState: OpwBackfillUiState = .idle
    var onAcceptBackfill: () -> Void = {}
    var onDeclineBackfill: () -> Void = {}
    var onOpened: () -> Void = {}
    let onDismiss: () -> Void

    private var sortedPoints: [PriceHistoryPoint] {
        points.sorted { $0.atMillis < $1.atMillis }
    }

    private var bestPrice: Double? {
        watch.lastLowestPrice ?? [watch.lastWellcomePrice, watch.lastParknshopPrice].compactMap { $0 }.min()
    }

    var body: some View {
        StandardNavDialog(
            title: l10n.text("價錢走勢", "Price Trend"),
            systemImage: "chart.line.uptrend.xyaxis",
            accentColor: RBColor.crimsonSolid,
            onDismiss: onDismiss,
            // v92（Android v54.49 對齊）：底部掣改做「取消」（StandardNavDialog
            // 本身已經冇返回箭嘴、右邊 X 已經係圓灰底、底部掣固定唔跟內容捲）。
            dismissLabel: l10n.text("取消", "Cancel")
        ) {
            VStack(alignment: .leading, spacing: 14) {
                productHeader
                chartCard
                currentPricesCard
                addWatchButton
                Button {
                    onViewDetails()
                } label: {
                    Text(l10n.text("查看詳情", "View details"))
                        .font(.system(size: 15))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .frame(maxWidth: .infinity)
                }
            }
            .onAppear { onOpened() }
        }
    }

    private var productHeader: some View {
        HStack(spacing: 12) {
            Group {
                if let urlString = watch.imageUrl, let url = URL(string: urlString) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            trendPlaceholder
                        }
                    }
                } else {
                    trendPlaceholder
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .background(RBColor.trendWash, in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(watch.productName)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .lineLimit(2)
                Text(l10n.text("價格走勢 · 過去3個月", "Price trend · Past 3 months"))
                    .font(.system(size: 14))
                    .foregroundStyle(RBColor.warmSandSubtext)
            }
            Spacer(minLength: 0)
        }
    }

    private var trendPlaceholder: some View {
        ZStack {
            RBColor.trendWash
            Image(systemName: "tag.fill")
                .font(.system(size: 22))
                .foregroundStyle(RBColor.warmSandSubtext)
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                legendDot(color: RBColor.wellcomeRed, label: l10n.text("惠康", "Wellcome"))
                legendDot(color: RBColor.parknshopBlue, label: l10n.text("百佳", "PARKnSHOP"))
                Spacer()
                if !sortedPoints.isEmpty {
                    Text(l10n.text("\(sortedPoints.count) 個數據點", "\(sortedPoints.count) data points"))
                        .font(.system(size: 13))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .monospacedDigit()
                }
            }
            PriceTrendChart(points: sortedPoints, isEnglish: l10n.language == .en)
                .frame(height: 232)
            if sortedPoints.isEmpty {
                Text(l10n.text(
                    "暫時未有走勢記錄，查價後會開始累積。",
                    "No price history yet — it starts accumulating after price checks."
                ))
                .font(.system(size: 14))
                .foregroundStyle(RBColor.warmSandSubtext)
            } else if sortedPoints.count < 2 {
                Text(l10n.text(
                    "走勢記錄累積中：暫時得 \(sortedPoints.count) 個數據點，每次查價會自動記錄。",
                    "Building price history: \(sortedPoints.count) data point(s) so far; each price check adds one."
                ))
                .font(.system(size: 14))
                .foregroundStyle(RBColor.warmSandSubtext)
            }
            backfillSection
            Text(l10n.text(
                "歷史價錢來源：消費者委員會格價資訊通（經 DATA.GOV.HK）；本地記錄由查價當日起累積",
                "Historical prices: Consumer Council Online Price Watch (via DATA.GOV.HK); local records accumulate from your price checks."
            ))
            .font(.system(size: 11))
            .foregroundStyle(RBColor.warmSandSubtext)
        }
        .padding(14)
        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
    }

    /// v71 消委會歷史價回填：同意／載入中／之後再載入
    @ViewBuilder
    private var backfillSection: some View {
        switch backfillState {
        case .needsConsent:
            VStack(alignment: .leading, spacing: 8) {
                Text(l10n.text(
                    "下載消委會過去 90 日價錢（約 10 MB，一次性）嚟補齊走勢圖？",
                    "Download the past 90 days of Consumer Council prices (about 10 MB, one time) to fill in this chart?"
                ))
                .font(.system(size: 13))
                .foregroundStyle(RBColor.warmSandSubtext)
                HStack(spacing: 8) {
                    Button {
                        onDeclineBackfill()
                    } label: {
                        Text(l10n.text("唔使住", "Not now"))
                            .font(.system(size: 14))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    Button {
                        onAcceptBackfill()
                    } label: {
                        Text(l10n.text("下載回填", "Download"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(RBColor.coralCTA, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(l10n.text("正在載入消委會歷史價錢…", "Loading Consumer Council price history…"))
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.warmSandSubtext)
            }
        case .declined:
            Button {
                onAcceptBackfill()
            } label: {
                Text(l10n.text("載入消委會歷史價錢（約 10 MB）", "Load Consumer Council history (about 10 MB)"))
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.coralCTA)
            }
        case .unavailable:
            Text(l10n.text(
                "暫時載入唔到歷史價錢，下次開圖再試。",
                "Couldn't load price history right now; will retry next time."
            ))
            .font(.system(size: 13))
            .foregroundStyle(RBColor.warmSandSubtext)
        case .idle, .done:
            EmptyView()
        }
    }

    private var currentPricesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(l10n.text("目前價格", "Current Prices"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
            priceRow(
                color: RBColor.wellcomeRed,
                storeName: l10n.text("惠康", "Wellcome"),
                price: watch.lastWellcomePrice
            )
            priceRow(
                color: RBColor.parknshopBlue,
                storeName: l10n.text("百佳", "PARKnSHOP"),
                price: watch.lastParknshopPrice
            )
            if let summary = PriceTrendSummary.from(points: sortedPoints).lowest30d {
                Text(l10n.text(
                    "過去30日最低 \(formatTrendPrice(summary))",
                    "Lowest in 30 days: \(formatTrendPrice(summary))"
                ))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(RBColor.wellcomeRed)
            }
        }
        .padding(14)
        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
    }

    private var addWatchButton: some View {
        Button {
            onAddWatch()
        } label: {
            Text(isAlreadyTracked
                ? l10n.text("已加入追蹤", "Already Tracking")
                : l10n.text("加入追蹤", "Add to Price Watch"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(isAlreadyTracked ? RBColor.warmSandSubtext : .white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(isAlreadyTracked ? RBColor.darkWarmBorder : RBColor.coralCTA,
                            in: RoundedRectangle(cornerRadius: 12))
        }
        .disabled(isAlreadyTracked)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(RBColor.warmIvoryText)
        }
    }

    private func priceRow(color: Color, storeName: String, price: Double?) -> some View {
        let isBest = bestPrice != nil && price != nil && price! <= bestPrice! + 0.001
        return HStack(spacing: 8) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(storeName)
                .font(.system(size: 16))
                .foregroundStyle(RBColor.warmIvoryText)
            Spacer()
            if isBest {
                Text(l10n.text("最平", "Best"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(RBColor.emeraldSolid, in: RoundedRectangle(cornerRadius: 8))
            }
            Text(formatTrendPrice(price))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
                .monospacedDigit()
        }
    }
}

/// 走勢價錢格式：整數唔顯示小數，否則兩位小數（同 Android 一致）。
func formatTrendPrice(_ price: Double?) -> String {
    guard let price else { return "—" }
    if price.truncatingRemainder(dividingBy: 1) == 0 {
        return "$\(Int(price))"
    }
    return String(format: "$%.2f", price)
}

/// v68 價錢走勢：價格追蹤卡上面嘅迷你走勢線（折線＋尾點）。
struct PriceSparkline: View {
    let points: [Double]
    var color: Color = RBColor.wellcomeRed

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            if points.count >= 2, size.width > 0, size.height > 0 {
                let minValue = points.min() ?? 0
                let maxValue = points.max() ?? 0
                let range = maxValue - minValue > 0 ? maxValue - minValue : 1
                let topPad: CGFloat = 3
                let bottomPad: CGFloat = 3
                let stepX = size.width / CGFloat(points.count - 1)
                let pts: [CGPoint] = points.enumerated().map { index, value in
                    CGPoint(
                        x: CGFloat(index) * stepX,
                        y: size.height - bottomPad
                            - CGFloat((value - minValue) / range) * (size.height - topPad - bottomPad)
                    )
                }
                ZStack {
                    Path { path in
                        path.move(to: pts[0])
                        for point in pts.dropFirst() {
                            path.addLine(to: point)
                        }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    if let last = pts.last {
                        Circle()
                            .fill(color)
                            .frame(width: 6, height: 6)
                            .position(last)
                    }
                }
            }
        }
    }
}

/// 3 個月走勢圖（SwiftUI Path 手畫，唔使新依賴）。
/// 百佳藍線、惠康紅線；斷線代表嗰日冇嗰間店嘅價錢；最低點有標記。
private struct PriceTrendChart: View {
    let points: [PriceHistoryPoint]
    let isEnglish: Bool

    var body: some View {
        GeometryReader { proxy in
            let labelHeight: CGFloat = 22
            let chartWidth = proxy.size.width
            let chartHeight = max(proxy.size.height - labelHeight, 0)
            let allValues = points.flatMap { [$0.wellcomePrice, $0.parknshopPrice].compactMap { $0 } }

            if points.isEmpty || allValues.isEmpty || chartWidth <= 0 || chartHeight <= 0 {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(RBColor.darkCardElevated)
                    Text(isEnglish ? "No data yet" : "暫時未有數據")
                        .font(.system(size: 15))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
                .frame(width: chartWidth, height: chartHeight)
            } else {
                chartBody(width: chartWidth, height: chartHeight, labelHeight: labelHeight, values: allValues)
            }
        }
    }

    private func chartBody(width: CGFloat, height: CGFloat, labelHeight: CGFloat, values: [Double]) -> some View {
        let nowMillis = Int64(Date().timeIntervalSince1970 * 1000)
        let windowStart = nowMillis - 90 * 24 * 60 * 60 * 1000
        let windowSpan = Double(nowMillis - windowStart)
        var minValue = values.min() ?? 0
        var maxValue = values.max() ?? 0
        if abs(maxValue - minValue) < 0.001 {
            minValue -= maxValue * 0.05 + 0.5
            maxValue += maxValue * 0.05 + 0.5
        }
        let pad = (maxValue - minValue) * 0.12
        minValue -= pad
        maxValue += pad
        let range = maxValue - minValue

        func xFor(_ millis: Int64) -> CGFloat {
            CGFloat(min(max(Double(millis - windowStart) / windowSpan, 0), 1)) * width
        }
        func yFor(_ value: Double) -> CGFloat {
            let frac = CGFloat((value - minValue) / range)
            return height - (frac * (height - 16) + 8)
        }

        let series: [(values: [Double?], color: Color)] = [
            (points.map { $0.wellcomePrice }, RBColor.wellcomeRed),
            (points.map { $0.parknshopPrice }, RBColor.parknshopBlue)
        ]
        let lowest = points.compactMap { point in
            point.effectiveLowest.map { (point: point, value: $0) }
        }.min { $0.value < $1.value }
        let labelIndices: [Int] = points.count <= 4
            ? Array(points.indices)
            : (0..<4).map { $0 * (points.count - 1) / 3 }

        return ZStack(alignment: .topLeading) {
            // 格線
            ForEach([0.25, 0.5, 0.75], id: \.self) { frac in
                Path { path in
                    path.move(to: CGPoint(x: 0, y: height * CGFloat(frac)))
                    path.addLine(to: CGPoint(x: width, y: height * CGFloat(frac)))
                }
                .stroke(RBColor.chartGrid, lineWidth: 1)
            }

            // 兩條線（斷線：嗰日冇價就斷開）＋數據點
            ForEach(Array(series.enumerated()), id: \.offset) { _, entry in
                let segments = segmentsFor(values: entry.values, xFor: xFor, yFor: yFor)
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    if segment.count >= 2 {
                        Path { path in
                            path.move(to: segment[0])
                            for point in segment.dropFirst() {
                                path.addLine(to: point)
                            }
                        }
                        .stroke(entry.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                }
                ForEach(Array(entry.values.enumerated()), id: \.offset) { index, value in
                    if let value {
                        Circle()
                            .fill(entry.color)
                            .frame(width: 6, height: 6)
                            .position(x: xFor(points[index].atMillis), y: yFor(value))
                    }
                }
            }

            // 最低價標記
            if let lowest {
                let cx = xFor(lowest.point.atMillis)
                let cy = yFor(lowest.value)
                Circle()
                    .fill(RBColor.wellcomeRed)
                    .frame(width: 11, height: 11)
                    .position(x: cx, y: cy)
                Circle()
                    .fill(.white)
                    .frame(width: 5, height: 5)
                    .position(x: cx, y: cy)
                Text(isEnglish ? "Low \(formatTrendPrice(lowest.value))" : "最低 \(formatTrendPrice(lowest.value))")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(RBColor.wellcomeRed, in: RoundedRectangle(cornerRadius: 9))
                    .position(
                        x: min(max(cx, 44), max(width - 44, 44)),
                        y: max(cy - 22, 12)
                    )
            }

            // 月份標籤（最多 4 個，均勻取點）
            ForEach(Array(Set(labelIndices)).sorted(), id: \.self) { index in
                Text(monthLabel(millis: points[index].atMillis))
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.warmMutedHint)
                    .position(
                        x: min(max(xFor(points[index].atMillis), 18), max(width - 18, 18)),
                        y: height + labelHeight / 2
                    )
            }
        }
        .frame(width: width, height: height + labelHeight)
    }

    private func segmentsFor(
        values: [Double?],
        xFor: (Int64) -> CGFloat,
        yFor: (Double) -> CGFloat
    ) -> [[CGPoint]] {
        var segments: [[CGPoint]] = []
        var current: [CGPoint] = []
        for (index, value) in values.enumerated() {
            if let value {
                current.append(CGPoint(x: xFor(points[index].atMillis), y: yFor(value)))
            } else if !current.isEmpty {
                segments.append(current)
                current = []
            }
        }
        if !current.isEmpty {
            segments.append(current)
        }
        return segments
    }

    private func monthLabel(millis: Int64) -> String {
        let date = Date(timeIntervalSince1970: Double(millis) / 1000)
        let month = Calendar.current.component(.month, from: date)
        return isEnglish ? "\(month)" : "\(month)月"
    }
}
