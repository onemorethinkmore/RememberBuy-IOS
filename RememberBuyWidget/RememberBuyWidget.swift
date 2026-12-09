import SwiftUI
import WidgetKit

// v76 主頁小工具（Android v54.33 移植）：
// - 細版（systemSmall）：記住買 + 目前清單未購數量（連清單名）
// - 中版（systemMedium）：再加今日特價總數、關注中有特價／訂閱配對數
// 數據嚟自 App Group 快照（Shared/WidgetSnapshot.swift），extension 唔上網、唔登入。
// 冇快照（未開過 App，或者簽名工具剝走咗 App Group，例如 Sideloadly）
// 就顯示空狀態，唔顯示假數字。撳小工具開 App（系統預設行為）。

struct RememberBuyWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct RememberBuyWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> RememberBuyWidgetEntry {
        RememberBuyWidgetEntry(date: Date(), snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (RememberBuyWidgetEntry) -> Void) {
        completion(RememberBuyWidgetEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RememberBuyWidgetEntry>) -> Void) {
        let entry = RememberBuyWidgetEntry(date: Date(), snapshot: WidgetSnapshotStore.load())
        // App 寫快照時會主動 reload；30 分鐘後再刷一次做後備
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct RememberBuyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: RememberBuyWidgetEntry

    private var isEnglish: Bool { entry.snapshot?.isEnglish ?? false }
    private func text(_ zh: String, _ en: String) -> String { isEnglish ? en : zh }

    var body: some View {
        Group {
            if family == .systemMedium {
                mediumView
            } else {
                smallView
            }
        }
        .containerBackground(for: .widget) {
            Color(uiColor: .systemBackground)
        }
    }

    // MARK: - 細版

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            Spacer(minLength: 0)
            if let count = entry.snapshot?.unpurchasedCount {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(count)")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(text("件未購", "to buy"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                if let listName = entry.snapshot?.listName, !listName.isEmpty {
                    Text(listName)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - 中版

    private var mediumView: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                header
                Spacer(minLength: 0)
                if let count = entry.snapshot?.unpurchasedCount {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(count)")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                        Text(text("件未購", "to buy"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    if let listName = entry.snapshot?.listName, !listName.isEmpty {
                        Text(listName)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    emptyState
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hasSpecialsLines {
                VStack(alignment: .leading, spacing: 8) {
                    if let total = entry.snapshot?.specialsTotal {
                        statLine(
                            icon: "tag.fill",
                            color: Color(red: 0.89, green: 0.09, blue: 0.22), // 惠康紅 #E31837
                            label: text("今日特價", "Today's specials"),
                            value: total
                        )
                    }
                    if let watch = entry.snapshot?.watchMatchCount {
                        statLine(
                            icon: "star.fill",
                            color: .orange,
                            label: text("關注中有特價", "Watched on offer"),
                            value: watch
                        )
                    }
                    if let keyword = entry.snapshot?.keywordMatchCount {
                        statLine(
                            icon: "bell.fill",
                            color: Color(red: 0, green: 0.37, blue: 0.72), // 百佳藍 #005EB8
                            label: text("訂閱配對", "Keyword matches"),
                            value: keyword
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var hasSpecialsLines: Bool {
        let s = entry.snapshot
        return s?.specialsTotal != nil || s?.watchMatchCount != nil || s?.keywordMatchCount != nil
    }

    // MARK: - 共用

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "cart.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.29)) // 主色 #FF6B4A
            Text(text("記住買", "RememberBuy"))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }

    private var emptyState: some View {
        Text(text("開 App 後會顯示未購數量", "Open the app to see your list"))
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func statLine(icon: String, color: Color, label: String, value: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 16)
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text("\(value)")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
        }
    }
}

struct RememberBuyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshotStore.widgetKind, provider: RememberBuyWidgetProvider()) { entry in
            RememberBuyWidgetView(entry: entry)
        }
        .configurationDisplayName("記住買")
        .description("顯示目前清單未購數量同今日特價。Shows items to buy and today's specials.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct RememberBuyWidgetBundle: WidgetBundle {
    var body: some Widget {
        RememberBuyWidget()
    }
}
