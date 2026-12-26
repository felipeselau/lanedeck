import Foundation

public enum ActivityPeriod: String, CaseIterable, Sendable {
    case today, threeDays, sevenDays, thirtyDays, always

    public var days: Int? {
        switch self {
        case .today: 1
        case .threeDays: 3
        case .sevenDays: 7
        case .thirtyDays: 30
        case .always: nil
        }
    }

    public func start(now: Date, calendar: Calendar) -> Date? {
        days.flatMap { calendar.date(byAdding: .day, value: 1 - $0, to: calendar.startOfDay(for: now)) }.map(calendar.startOfDay)
    }
}

extension RepositoryGroup {
    public var isAlwaysShown: Bool {
        !isReadable || !attention.isEmpty || items.contains { !$0.agents.isEmpty || !$0.servers.isEmpty }
    }

    public var isUnsaved: Bool { items.contains(where: \.isUnsaved) }

    public func fits(_ period: ActivityPeriod, now: Date, calendar: Calendar) -> Bool {
        guard !isAlwaysShown, let start = period.start(now: now, calendar: calendar) else { return true }
        return lastActivity >= start
    }
}
