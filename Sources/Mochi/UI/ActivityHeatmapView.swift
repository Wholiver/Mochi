import SwiftUI

// MARK: - Models

public struct ActivityDay: Identifiable, Equatable {
    public let id: String
    public let date: Date
    public let level: Int // 0...3
    public let count: Int

    public static let idFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    public init(id: String? = nil, date: Date, level: Int, count: Int) {
        self.date = date
        self.level = min(3, max(0, level))
        self.count = max(0, count)
        self.id = id ?? Self.idFormatter.string(from: date)
    }

    public init(date: Date, level: Int, count: Int) {
        self.init(id: nil, date: date, level: level, count: count)
    }
}

public struct ActivityStats: Equatable {
    public let total: Int
    public let activeDays: Int
    public let currentStreak: Int
    public let bestStreak: Int
    public let todayCount: Int
    public let weekCount: Int

    public static let zero = ActivityStats(
        total: 0, activeDays: 0, currentStreak: 0, bestStreak: 0, todayCount: 0, weekCount: 0
    )
}

// MARK: - Store (telemetry & local activity)

@MainActor
public enum ActivityStore {
    public static let weeks = 22
    public static let rows = 7

    /// Aggregate user-initiated prompts per day ("yyyy-MM-dd") from Mochi's own local sessions.
    public static func localActivityCounts() -> [String: Int] {
        var counts: [String: Int] = [:]

        for session in AgentState.shared.chatSessions {
            for message in session.messages where message.role == "user" {
                let key = ActivityDay.idFormatter.string(from: message.timestamp)
                counts[key, default: 0] += 1
            }
        }

        return counts
    }

    /// Build activity ending this week. When offline or before remote telemetry arrives,
    /// populates counts from real local sessions and tasks (or 0 if none). Never generates fake pseudo-random numbers.
    public static func days(weeks: Int = 22, liveBoost: Int = 0, reference: Date = Date()) -> [ActivityDay] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: reference)
        let weekday = cal.component(.weekday, from: today) // 1=Sun ... 7=Sat
        // Align grid to Monday-first columns (GitHub-style Sunday-first uses weekday-1; we use Mon=0)
        let mondayOffset = (weekday + 5) % 7 // Mon=0 ... Sun=6
        guard let endOfWeek = cal.date(byAdding: .day, value: 6 - mondayOffset, to: today),
              let start = cal.date(byAdding: .day, value: -(weeks * 7 - 1), to: endOfWeek) else {
            return []
        }

        let localCounts = localActivityCounts()

        var result: [ActivityDay] = []
        result.reserveCapacity(weeks * rows)

        for offset in 0..<(weeks * rows) {
            guard let date = cal.date(byAdding: .day, value: offset, to: start) else { continue }
            let dayStart = cal.startOfDay(for: date)
            let isFuture = dayStart > today
            let isToday = dayStart == today
            let dateKey = ActivityDay.idFormatter.string(from: dayStart)

            if isFuture {
                result.append(ActivityDay(id: dateKey, date: dayStart, level: 0, count: 0))
                continue
            }

            var count = localCounts[dateKey] ?? 0
            if isToday && liveBoost > 0 {
                count = max(count, liveBoost)
            }
            result.append(ActivityDay(id: dateKey, date: dayStart, level: level(for: count), count: count))
        }
        return result
    }

    public static func stats(from days: [ActivityDay], reference: Date = Date()) -> ActivityStats {
        let cal = Calendar.current
        let today = cal.startOfDay(for: reference)
        let total = days.reduce(0) { $0 + $1.count }
        let activeDays = days.filter { $0.count > 0 && $0.date <= today }.count
        let todayCount = days.first(where: { cal.isDate($0.date, inSameDayAs: today) })?.count ?? 0

        let weekAgo = cal.date(byAdding: .day, value: -6, to: today) ?? today
        let weekCount = days
            .filter { $0.date >= weekAgo && $0.date <= today }
            .reduce(0) { $0 + $1.count }

        // Streaks: walk from oldest → newest for best; from today backward for current
        var best = 0
        var run = 0
        for day in days where day.date <= today {
            if day.count > 0 {
                run += 1
                best = max(best, run)
            } else {
                run = 0
            }
        }

        var current = 0
        for day in days.reversed() where day.date <= today {
            if day.count > 0 {
                current += 1
            } else if cal.isDate(day.date, inSameDayAs: today) {
                continue // today empty doesn't break yet — allow yesterday streak
            } else {
                break
            }
        }

        return ActivityStats(
            total: total,
            activeDays: activeDays,
            currentStreak: current,
            bestStreak: best,
            todayCount: todayCount,
            weekCount: weekCount
        )
    }

    public static func color(for level: Int, highlighted: Bool = false) -> Color {
        let base: Double
        switch level {
        case 1: base = 0.22
        case 2: base = 0.55
        case 3: base = 0.9
        default: base = 0.06
        }
        return Color.white.opacity(highlighted ? min(1, base + 0.12) : base)
    }

    public static func level(for count: Int) -> Int {
        switch count {
        case 0: return 0
        case 1...2: return 1
        case 3...5: return 2
        default: return 3
        }
    }
}

// MARK: - View

public struct ActivityHeatmapView: View {
    public let liveBoost: Int
    public var onStatsChange: ((ActivityStats) -> Void)?

    @State private var hovered: ActivityDay?
    @State private var days: [ActivityDay] = []
    @State private var stats: ActivityStats = .zero
    @State private var remoteDays: [ActivityDay]? = nil

    private let rows = ActivityStore.rows
    private let columns = ActivityStore.weeks

    public init(liveBoost: Int = 0, onStatsChange: ((ActivityStats) -> Void)? = nil) {
        self.liveBoost = liveBoost
        self.onStatsChange = onStatsChange
    }

    public var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 3
            let usableW = max(0, geo.size.width)
            let usableH = max(0, geo.size.height)
            let cell = min(
                (usableW - spacing * CGFloat(columns - 1)) / CGFloat(columns),
                (usableH - spacing * CGFloat(rows - 1)) / CGFloat(rows)
            )
            let totalW = cell * CGFloat(columns) + spacing * CGFloat(columns - 1)
            let totalH = cell * CGFloat(rows) + spacing * CGFloat(rows - 1)

            ZStack(alignment: .topLeading) {
                grid(cell: cell, spacing: spacing)
                    .frame(width: totalW, height: totalH)

                if let hovered {
                    tooltip(for: hovered)
                        .offset(
                            x: tooltipX(for: hovered, cell: cell, spacing: spacing, totalW: totalW),
                            y: -18
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(2)
                }
            }
            .frame(width: totalW, height: totalH)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .onAppear { reload() }
        .onChange(of: liveBoost) { _ in reload() }
    }

    // MARK: Subviews

    private func grid(cell: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(0..<columns, id: \.self) { col in
                VStack(spacing: spacing) {
                    ForEach(0..<rows, id: \.self) { row in
                        let idx = col * rows + row
                        if idx < days.count {
                            let day = days[idx]
                            cellView(day: day, cell: cell)
                        } else {
                            RoundedRectangle(cornerRadius: max(1, cell * 0.18))
                                .fill(ActivityStore.color(for: 0))
                                .frame(width: cell, height: cell)
                        }
                    }
                }
            }
        }
    }

    private func cellView(day: ActivityDay, cell: CGFloat) -> some View {
        let isHovered = hovered?.id == day.id
        let isToday = Calendar.current.isDateInToday(day.date)
        return RoundedRectangle(cornerRadius: max(1, cell * 0.18))
            .fill(ActivityStore.color(for: day.level, highlighted: isHovered))
            .overlay {
                if isToday {
                    RoundedRectangle(cornerRadius: max(1, cell * 0.18))
                        .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8)
                }
            }
            .frame(width: cell, height: cell)
            .contentShape(Rectangle())
            .onHover { inside in
                withAnimation(.easeOut(duration: 0.12)) {
                    hovered = inside ? day : (hovered?.id == day.id ? nil : hovered)
                }
            }
            .help(helpText(for: day))
    }

    private func tooltip(for day: ActivityDay) -> some View {
        HStack(spacing: 4) {
            Text(shortDate(day.date))
                .foregroundStyle(Color.white.opacity(0.7))
            Text(day.count == 0 ? L10n.t("无活动", "No activity") : L10n.t("\(day.count) 次", "\(day.count)"))
                .foregroundStyle(.white)
                .fontWeight(.semibold)
        }
        .font(.system(size: 9))
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Color.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
        .fixedSize()
    }

    // MARK: Helpers

    private static func makeShortDateFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = L10n.locale
        f.dateFormat = L10n.isChinese ? "M月d日 EEE" : "MMM d EEE"
        return f
    }

    private func reload() {
        if let base = remoteDays {
            let updated = mergeWithLive(baseDays: base, liveBoost: liveBoost)
            if days != updated {
                days = updated
            }
            let s = ActivityStore.stats(from: updated)
            if stats != s {
                stats = s
                onStatsChange?(s)
            }
        } else {
            let next = ActivityStore.days(weeks: columns, liveBoost: liveBoost)
            if days != next {
                days = next
            }
            let s = ActivityStore.stats(from: next)
            if stats != s {
                stats = s
                onStatsChange?(s)
            }
        }

        Task {
            if let (fetchedDays, _) = await AgentClient.shared.fetchHeatmap(weeks: columns) {
                await MainActor.run {
                    self.remoteDays = fetchedDays
                    let merged = self.mergeWithLive(baseDays: fetchedDays, liveBoost: self.liveBoost)
                    self.days = merged
                    let finalStats = ActivityStore.stats(from: merged)
                    self.stats = finalStats
                    self.onStatsChange?(finalStats)
                }
            }
        }
    }

    private func mergeWithLive(baseDays: [ActivityDay], liveBoost: Int) -> [ActivityDay] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let localCounts = ActivityStore.localActivityCounts()
        let todayKey = ActivityDay.idFormatter.string(from: today)
        let localToday = localCounts[todayKey] ?? 0
        let effectiveBoost = max(localToday, liveBoost)

        return baseDays.map { day in
            if cal.isDate(day.date, inSameDayAs: today) || day.id == todayKey {
                let count = max(day.count, effectiveBoost)
                let level = ActivityStore.level(for: count)
                return ActivityDay(id: day.id, date: day.date, level: level, count: count)
            }
            return day
        }
    }

    private func tooltipX(for day: ActivityDay, cell: CGFloat, spacing: CGFloat, totalW: CGFloat) -> CGFloat {
        guard let idx = days.firstIndex(where: { $0.id == day.id }) else { return 0 }
        let col = idx / rows
        let x = CGFloat(col) * (cell + spacing)
        // Keep tooltip roughly over the column, clamp inside grid
        return min(max(x - 20, 0), max(0, totalW - 72))
    }

    private func helpText(for day: ActivityDay) -> String {
        let d = shortDate(day.date)
        return day.count == 0
            ? L10n.t("\(d) · 无活动", "\(d) · No activity")
            : L10n.t("\(d) · \(day.count) 次活动", "\(d) · \(day.count) activities")
    }

    private func shortDate(_ date: Date) -> String {
        Self.makeShortDateFormatter().string(from: date)
    }
}
