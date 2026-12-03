//
//  ShelfDates.swift
//  Trop
//

import Foundation

/// The dates of YouTube Music's history shelves, whose titles are in English.
enum ShelfDates {
    /// The day of one of YouTube's section titles ("Today", "Monday", "November 12"), which the
    /// app asks for in English. Nil for a title in another form.
    static func day(forTitle title: String, now: Date = Date()) -> Date? {
        let cal = Calendar.current
        let text = title.trimmingCharacters(in: .whitespaces)
        let today = cal.startOfDay(for: now)
        if text.caseInsensitiveCompare("Today") == .orderedSame { return today }
        if text.caseInsensitiveCompare("Yesterday") == .orderedSame { return cal.date(byAdding: .day, value: -1, to: today) }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "EEEE"
        for offset in 2...7 {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            if formatter.string(from: day).caseInsensitiveCompare(text) == .orderedSame { return day }
        }
        for template in ["MMMMd", "MMMd"] {
            formatter.setLocalizedDateFormatFromTemplate(template)
            guard let parsed = formatter.date(from: text) else { continue }
            var parts = cal.dateComponents([.month, .day], from: parsed)
            parts.year = cal.component(.year, from: now)
            guard let day = cal.date(from: parts) else { continue }
            // No year in the title means the last 12 months.
            return day > today ? cal.date(byAdding: .year, value: -1, to: day) : day
        }
        for template in ["MMMMdy", "MMMdy"] {
            formatter.setLocalizedDateFormatFromTemplate(template)
            if let day = formatter.date(from: text) { return cal.startOfDay(for: day) }
        }
        return nil
    }

    // ponytail: YouTube dates its history only by shelf ("Today", "Last week",
    // "September"), so each song gets one day inside its shelf's period and
    // counts as one play; a recap near a month's edge can be off by a few days.
    /// A day inside the period a history shelf covers. Requests use `hl=en`,
    /// so the titles are English. nil for a title it can't place.
    static func periodDate(_ title: String, now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        func daysAgo(_ days: Int) -> Date? { calendar.date(byAdding: .day, value: -days, to: today) }
        switch title.lowercased() {
        case "today": return today
        case "yesterday": return daysAgo(1)
        case "this week": return daysAgo(2)
        case "last week": return daysAgo(7)
        case "this month": return daysAgo(14)
        case "last month": return calendar.date(byAdding: .month, value: -1, to: today)
        default:
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            for format in ["MMMM yyyy", "MMMM"] {
                formatter.dateFormat = format
                guard let parsed = formatter.date(from: title) else { continue }
                var parts = calendar.dateComponents([.year, .month], from: parsed)
                if format == "MMMM" {
                    // "September" alone is the most recent September.
                    let thisYear = calendar.component(.year, from: now)
                    parts.year = (parts.month ?? 0) > calendar.component(.month, from: now) ? thisYear - 1 : thisYear
                }
                parts.day = 15
                return calendar.date(from: parts)
            }
            return nil
        }
    }
}
