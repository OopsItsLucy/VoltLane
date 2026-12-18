import Foundation

struct PlotDay: Identifiable, Equatable {
    let date: Date
    let km: Double?
    var id: String { dayID(date) }
    var label: String {
        let w = localCalendar.component(.weekday, from: date) - 1
        return [L("So"), L("Mo"), L("Di"), L("Mi"), L("Do"), L("Fr"), L("Sa")][w]
    }
    var day: String { String(localCalendar.component(.day, from: date)) }
}

/// One chart page. The calendar view uses ISO Monday through Sunday, while
/// a rolling page includes seven, fourteen or thirty complete local dates.
struct MileageWeek: Identifiable, Equatable {
    let start: Date
    let days: [PlotDay]
    let today: Date
    let number: Int

    var id: String { dayID(start) }
    var isCurrent: Bool { days.contains { $0.date == today } }
    var elapsed: Int { days.filter { $0.date <= today }.count }
    var distances: [Double] { days.compactMap(\.km) }
    var total: Double? {
        let known = distances
        return known.isEmpty ? nil : known.reduce(0, +)
    }
    var mean: Double? { total.map { $0 / Double(max(1, distances.count)) } }
    var maximum: Double? { distances.max() }
    func selected(_ id: String?) -> PlotDay? {
        let past = days.filter { $0.date <= today }
        return past.first { $0.id == id } ?? past.last(where: { $0.km != nil }) ?? past.last
    }
    func rangeLabel(_ locale: Locale) -> String {
        let f = DateIntervalFormatter()
        f.locale = locale
        f.timeZone = displayZone
        f.dateTemplate = "dMMMyyyy"
        return f.string(from: start, to: days.last?.date ?? start)
    }
}

struct MileageWeeks {
    let weeks: [MileageWeek]
    let rollingDays: Int?
    var calendarMode: Bool { rollingDays == nil }
    static var calendar: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = displayZone
        return c
    }
    // ISO pages skip weeks without data. Rolling pages preserve the exact
    // step size even across a gap. A nil reading is never a zero-distance day.
    init(_ car: Telemetry, now: Date, days: Int = 0) {
        let span = [7,14,30].contains(days) ? days : 0
        rollingDays = span > 0 ? span : nil
        let c = Self.calendar
        let today = c.startOfDay(for: now)
        func monday(_ date: Date) -> Date {
            let days = (c.component(.weekday, from: date) + 5) % 7
            return c.date(byAdding: .day, value: -days, to: c.startOfDay(for: date)) ?? date
        }
        var entries: [Date: Double] = [:]
        var starts: Set<Date> = [monday(today)]
        for row in car.report?.daily ?? [] {
            guard let raw = calendarDate(row.date), (0...5000).contains(row.km) else { continue }
            let date = c.startOfDay(for: raw)
            guard date <= today, entries[date] == nil else { continue }
            entries[date] = date == today ? car.dayDistance(date) : row.km
            if span == 0 { starts.insert(monday(date)) }
        }
        if span > 0 {
            // Anchor the last page to today. Use civil dates, not seconds
            // since midnight, so a change of clocks cannot skip a day.
            let oldest = entries.keys.min() ?? today
            let age = max(0,c.dateComponents([.day],from:oldest,to:today).day ?? 0)
            starts = Set((0...(age / span)).compactMap { page in
                c.date(byAdding:.day,value:1 - (page + 1) * span,to:today)
            })
            if starts.isEmpty { starts = [today] }
        }
        weeks = starts.sorted().map { start in
            let days = (0..<(span == 0 ? 7 : span)).compactMap { offset -> PlotDay? in
                guard let date = c.date(byAdding: .day, value: offset, to: start) else { return nil }
                return PlotDay(date: date, km: entries[date])
            }
            return MileageWeek(start: start, days: days, today: today, number: c.component(.weekOfYear, from: start))
        }
    }

    var latest: String { weeks.last!.id } // today's ISO week is always included
    func index(_ id: String?) -> Int { weeks.firstIndex { $0.id == id } ?? weeks.count - 1 }
    func adjacent(_ id: String?, by offset: Int) -> String? {
        guard offset == -1 || offset == 1 else { return nil }
        let i = index(id) + offset
        return weeks.indices.contains(i) ? weeks[i].id : nil
    }
}
