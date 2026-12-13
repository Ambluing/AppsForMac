import SwiftUI

enum QuotaPeriod: Int, CaseIterable {
    case week = 10080
    case fiveHours = 300

    var title: String { self == .week ? "每周" : "每 5 小时" }
    var segments: Int { self == .week ? 7 : 5 }

    private static let weeklyDailyShares = [0.20, 0.16, 0.16, 0.15, 0.13, 0.11, 0.09]

    func share(for segment: Int) -> Double {
        self == .week ? Self.weeklyDailyShares[segment] : 1 / Double(segments)
    }

    func budgetBefore(_ segment: Int) -> Double {
        self == .week ? Self.weeklyDailyShares.prefix(segment).reduce(0, +) : Double(segment) / Double(segments)
    }

    func budget(at elapsed: Double) -> (current: Double, previous: Double, grayThreshold: Double) {
        let position = elapsed * Double(segments)
        let segment = min(segments - 1, Int(position))
        guard self == .week else {
            return (elapsed, budgetBefore(segment), budgetBefore(segment + 1))
        }
        let previous = budgetBefore(segment)
        let dailyShare = share(for: segment)
        return (previous + dailyShare * (position - Double(segment)), previous, previous + dailyShare)
    }
}

struct QuotaWindow: Codable {
    let usedPercent: Double
    let windowDurationMins: Int?
    let resetsAt: TimeInterval?

    var fraction: Double { min(1, max(0, usedPercent / 100)) }
    var resetDate: Date? { resetsAt.map(Date.init(timeIntervalSince1970:)) }

    func expectedUsedFraction(for period: QuotaPeriod, at date: Date) -> Double? {
        expectedBudget(for: period, at: date)?.current
    }

    func pace(for period: QuotaPeriod, at date: Date) -> QuotaPace? {
        guard let budget = expectedBudget(for: period, at: date) else { return nil }
        let roundingTolerance = 1e-9
        if usedPercent > budget.grayThreshold * 100 + roundingTolerance { return .over }
        if usedPercent < budget.previous * 100 - roundingTolerance { return .under }
        return .onPace
    }

    private func expectedBudget(for period: QuotaPeriod, at date: Date)
        -> (current: Double, previous: Double, grayThreshold: Double)? {
        guard let resetDate, resetDate > date else { return nil }
        let elapsed = max(0, 1 - resetDate.timeIntervalSince(date) / Double(period.rawValue * 60))
        return period.budget(at: elapsed)
    }
}

enum QuotaPace {
    case over, under, onPace

    func label(for period: QuotaPeriod) -> String {
        switch self {
        case .over: return period == .week ? "超过当日预算" : "超过本小时预算"
        case .under: return "低于上一时段预期"
        case .onPace: return "在预期范围内"
        }
    }
}

struct QuotaSample: Codable {
    let week: QuotaWindow?
    let fiveHours: QuotaWindow?
    let receivedAt: Date

    subscript(period: QuotaPeriod) -> QuotaWindow? {
        period == .week ? week : fiveHours
    }
}

struct RateLimitResponse: Decodable {
    struct Bucket: Decodable {
        let primary: QuotaWindow?
        let secondary: QuotaWindow?
    }

    let rateLimits: Bucket
    let rateLimitsByLimitId: [String: Bucket]?

    func sample(at date: Date) -> QuotaSample {
        let bucket = rateLimitsByLimitId?["codex"] ?? rateLimits
        let windows = [bucket.primary, bucket.secondary].compactMap { $0 }
        return QuotaSample(
            week: windows.first { $0.windowDurationMins == QuotaPeriod.week.rawValue },
            fiveHours: windows.first { $0.windowDurationMins == QuotaPeriod.fiveHours.rawValue },
            receivedAt: date
        )
    }
}

struct QuotaMeter {
    let period: QuotaPeriod
    let window: QuotaWindow?
    let now: Date
    let isStale: Bool

    var pace: QuotaPace? { isStale ? nil : window?.pace(for: period, at: now) }
    var expectedUsedFraction: Double? {
        isStale ? nil : window?.expectedUsedFraction(for: period, at: now)
    }

    var currentDay: Int? {
        guard period == .week, !isStale, let reset = window?.resetDate, reset > now else { return nil }
        let daysLeft = min(7, ceil(reset.timeIntervalSince(now) / 86_400))
        return 8 - Int(daysLeft)
    }

    var intensityColor: NSColor {
        if isStale || window == nil { return NSColor(srgbRed: 0.57, green: 0.63, blue: 0.72, alpha: 1) }
        let lastFilled = (0..<period.segments).last { fillFraction(for: $0) > 1e-9 }
        return segmentColor(for: lastFilled ?? 0)
    }

    var intensityTextColor: NSColor {
        let color = intensityColor.usingColorSpace(.deviceRGB) ?? intensityColor
        return NSColor(
            red: color.redComponent * 0.62,
            green: color.greenComponent * 0.62,
            blue: color.blueComponent * 0.62,
            alpha: 1
        )
    }

    func fillFraction(for index: Int) -> Double {
        guard let window, !isStale else { return 0 }
        let usedInSegment = window.fraction - period.budgetBefore(index)
        return min(1, max(0, usedInSegment / period.share(for: index)))
    }

    func segmentColor(for index: Int) -> NSColor {
        let tolerance = 1e-9
        let filled = fillFraction(for: index)
        let isLastFilled = index == period.segments - 1 || fillFraction(for: index + 1) <= tolerance
        if pace == .over && isLastFilled { return .systemGray }
        let segmentHasEnded = expectedUsedFraction.map { $0 >= period.budgetBefore(index + 1) - tolerance } ?? false
        if pace == .under || (filled >= 1 - tolerance && segmentHasEnded) { return .systemCyan }
        let hue = 0.34 * (1 - pow(filled, 1.25))
        return NSColor(calibratedHue: hue, saturation: 0.74, brightness: 0.91, alpha: 1)
    }
}
