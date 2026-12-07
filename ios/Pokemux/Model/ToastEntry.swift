import Foundation

/// A toast the app showed, kept in `AppModel.toastHistory` (navigation.md NAV-87a).
struct ToastEntry: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let date: Date

    /// Clock time to the second, led by the date when the toast was not shown today.
    func time(now: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = calendar.isDate(date, inSameDayAs: now) ? "HH:mm:ss" : "MMM d HH:mm:ss"
        return formatter.string(from: date)
    }
}
