import Foundation
import UserNotifications
import BackgroundTasks

/// "Trening za 2 sata" (TrainingAlerts.java): when the coach sets a start time on a session (session.time),
/// the athlete's phone shows a notification 2 hours before. There is no server push: the phone books the
/// reminders for the sessions it already has, after every sync. iOS also wakes the app now and then in the
/// background to sync (app refresh, when iOS decides), but only an app opened after the coach set the time is sure
/// to have it. The athlete can turn it off in Postavke (Prefs.trainingAlerts, on by default).
@MainActor
enum TrainingAlerts {
    static let beforeMin = 120
    static let prefix = "training-"
    static let refreshId = "com.coach.mojaaplikacija.refresh"
    /// iOS keeps at most 64 pending notifications; the morning questionnaire books up to 49.
    static let maxBooked = 12

    struct Due {
        let session: JSON
        let start: Date
        var at: Date { start.addingTimeInterval(-Double(beforeMin) * 60) }
        var key: String { session.string("id") + "@" + session.string("date") + "T" + Model.time(session) }
    }

    static var on: Bool {
        Store.shared.loggedIn && !Prefs.isCoach && !Prefs.athleteId.isEmpty && Prefs.trainingAlerts
    }

    /// Session date + time on this phone's clock, or nil without a time.
    static func start(_ s: JSON) -> Date? {
        guard let hm = Model.hm(Model.time(s)) else { return nil }
        let p = s.string("date").split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: hm.0, minute: hm.1))
    }

    /// The athlete's sessions (their groups) with a start time still ahead, soonest first.
    static func upcoming(_ store: Store, _ athleteId: String, _ now: Date) -> [Due] {
        Groups.visible(store, athleteId, store.all(Store.sessions))
            .compactMap { s in start(s).flatMap { $0 > now ? Due(session: s, start: $0) : nil } }
            .sorted { $0.start < $1.start }
    }

    static func title(_ d: Due, _ now: Date) -> String {
        let min = Int((d.start.timeIntervalSince(now) / 60).rounded())
        if min >= beforeMin - 10 { return "Trening za 2 sata" }
        if min >= 60 { return "Trening u " + Model.time(d.session) }
        return "Trening za \(max(1, min)) min"
    }

    static func text(_ d: Due) -> String {
        let s = d.session
        let day = s.string("date") == Fmt.today() ? "danas" : Fmt.niceRelative(s.string("date")).lowercased()
        var b = s.string("title", "Trening") + " " + day + " u " + Model.time(s)
        let items = s["items"].list.filter { $0.isObject && $0.string("type") != "note" }.map { Model.title($0) }.filter { !$0.isEmpty }
        if !items.isEmpty { b += "  ·  " + items.joined(separator: "  ·  ") }
        return b
    }

    /// Books the reminders again (removes the old ones first). Call after every sync and when the switch changes.
    static func schedule() {
        let center = UNUserNotificationCenter.current()
        let now = Date()
        let list = on ? upcoming(Store.shared, Prefs.athleteId, now) : []
        // keys (id@date T time) already booked or shown: a reminder iOS has delivered is not sent again
        var shown = Prefs.trainingAlerted
        var add: [UNNotificationRequest] = []
        for d in list.prefix(maxBooked) {
            let content = UNMutableNotificationContent()
            content.body = text(d)
            content.sound = .default
            let trigger: UNNotificationTrigger
            if d.at > now {
                content.title = title(d, d.at)
                if !shown.contains(d.key) { shown.insert(d.key, at: 0) }
                let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d.at)
                trigger = UNCalendarNotificationTrigger(dateMatching: c, repeats: false)
            } else {
                // the time came in less than 2 h before the start: one reminder now, once
                if shown.contains(d.key) { continue }
                shown.insert(d.key, at: 0)
                content.title = title(d, now)
                trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
            }
            add.append(UNNotificationRequest(identifier: prefix + d.key, content: content, trigger: trigger))
        }
        Prefs.trainingAlerted = Array(shown.prefix(60))
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map { $0.identifier }.filter { $0.hasPrefix(prefix) })
            for r in add { center.add(r) }
        }
    }

    // MARK: background refresh (BGAppRefreshTask; iOS decides when, often a few times a day)

    static func bookRefresh() {
        guard on, Store.shared.sharedOn else { return }
        let r = BGAppRefreshTaskRequest(identifier: refreshId)
        r.earliestBeginDate = Date().addingTimeInterval(2 * 3600)
        try? BGTaskScheduler.shared.submit(r)
    }

    static func backgroundRefresh() async {
        bookRefresh()
        guard on else { return }
        await Store.shared.sync()
        schedule()
    }
}
