// Siri & Shortcuts for Kālacakra (App Intents, iOS 16+).
//
// These intents run inside the app's process without opening the app: they read and write the same SQLite file the
// Flutter app uses (Documents/kalachakra.db, see lib/data/database.dart) with the same rules as lib/domain/thread.dart
// for the two operations they need: switch at "now", and stop at "now". When the Flutter UI is alive they tell it to
// reload; either way they re-arm the measure alert / idle reminder exactly as lib/domain/notice_plan.dart would, in
// the format flutter_local_notifications recognises, so its action buttons keep working.
import AppIntents
import Foundation
import SQLite3
import UserNotifications

// MARK: - The database

enum ThreadStoreError: Error {
  case unavailable
  case notFound
  case nothingRunning
  case nothingEarlier
}

// What Siri and Shortcuts say when an intent cannot be done (LocalizedStringResource is iOS 16+; the app targets 15).
@available(iOS 16.0, *)
extension ThreadStoreError: CustomLocalizedStringResourceConvertible {
  var localizedStringResource: LocalizedStringResource {
    switch self {
    case .unavailable: return "Open Kālacakra once to set up your thread."
    case .notFound: return "That activity no longer exists."
    case .nothingRunning: return "Nothing is running."
    case .nothingEarlier: return "There is nothing earlier on the thread to go back to."
    }
  }
}

struct ActivityRow {
  let id: String
  let title: String
  let kosha: String
  let sphere: String
  let quality: String
  let minutes: Int
  let rest: Bool
  let focusId: String?
  let focusTitle: String?
}

struct OpenSpan {
  let id: String
  let start: Int64
  let title: String
  let activityId: String?
  let vowId: String?
  let target: Int?
}

/// Minimal SQLite access. Every write is one IMMEDIATE transaction, so it never interleaves with the app's own writes.
final class ThreadStore {
  private var db: OpaquePointer?
  private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  init() throws {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let path = docs.appendingPathComponent("kalachakra.db").path
    guard FileManager.default.fileExists(atPath: path), sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
      throw ThreadStoreError.unavailable
    }
    sqlite3_busy_timeout(db, 5000)
  }

  deinit { sqlite3_close(db) }

  static var nowMs: Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }

  // -- tiny helpers --
  private func prepare(_ sql: String, _ args: [Any?] = []) -> OpaquePointer? {
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return nil }
    for (i, a) in args.enumerated() {
      let idx = Int32(i + 1)
      switch a {
      case let v as String: sqlite3_bind_text(st, idx, v, -1, SQLITE_TRANSIENT)
      case let v as Int64: sqlite3_bind_int64(st, idx, v)
      case let v as Int: sqlite3_bind_int64(st, idx, Int64(v))
      case let v as Bool: sqlite3_bind_int64(st, idx, v ? 1 : 0)
      default: sqlite3_bind_null(st, idx)
      }
    }
    return st
  }

  @discardableResult private func exec(_ sql: String, _ args: [Any?] = []) -> Bool {
    guard let st = prepare(sql, args) else { return false }
    defer { sqlite3_finalize(st) }
    return sqlite3_step(st) == SQLITE_DONE
  }

  private func text(_ st: OpaquePointer?, _ i: Int32) -> String? {
    guard sqlite3_column_type(st, i) != SQLITE_NULL, let c = sqlite3_column_text(st, i) else { return nil }
    return String(cString: c)
  }

  private func int(_ st: OpaquePointer?, _ i: Int32) -> Int64? {
    sqlite3_column_type(st, i) == SQLITE_NULL ? nil : sqlite3_column_int64(st, i)
  }

  private func transaction<T>(_ body: () throws -> T) throws -> T {
    exec("BEGIN IMMEDIATE")
    do {
      let r = try body()
      exec("COMMIT")
      return r
    } catch {
      exec("ROLLBACK")
      throw error
    }
  }

  // -- reading --
  func activities(matching q: String? = nil) -> [ActivityRow] {
    var sql = "SELECT a.id, a.title, a.kosha, a.sphere, a.quality, a.minutes, a.rest, a.focus_id, f.title FROM activities a LEFT JOIN focuses f ON f.id = a.focus_id AND f.archived = 0 WHERE a.archived = 0"
    var args: [Any?] = []
    if let q = q, !q.isEmpty {
      sql += " AND a.title LIKE ?"
      args.append("%\(q)%")
    }
    sql += " ORDER BY a.sort, a.title"
    guard let st = prepare(sql, args) else { return [] }
    defer { sqlite3_finalize(st) }
    var out: [ActivityRow] = []
    while sqlite3_step(st) == SQLITE_ROW {
      out.append(ActivityRow(id: text(st, 0)!, title: text(st, 1) ?? "", kosha: text(st, 2) ?? "prana", sphere: text(st, 3) ?? "outer",
                             quality: text(st, 4) ?? "sustain", minutes: Int(int(st, 5) ?? 0), rest: (int(st, 6) ?? 0) != 0,
                             focusId: text(st, 7), focusTitle: text(st, 8)))
    }
    return out
  }

  func activity(_ id: String) -> ActivityRow? { activities().first { $0.id == id } }

  /// Recently used activities, newest first, distinct.
  func recentActivityIds(limit: Int) -> [String] {
    guard let st = prepare("SELECT activity_id FROM spans WHERE activity_id IS NOT NULL AND vow_id IS NULL ORDER BY start_ms DESC LIMIT 200") else { return [] }
    defer { sqlite3_finalize(st) }
    var out: [String] = []
    while sqlite3_step(st) == SQLITE_ROW, out.count < limit {
      if let id = text(st, 0), !out.contains(id) { out.append(id) }
    }
    return out
  }

  /// The last span, if it is still open (what is being done now).
  func openSpan() -> OpenSpan? {
    guard let st = prepare("SELECT id, start_ms, end_ms, title, activity_id, vow_id, target FROM spans ORDER BY start_ms DESC, id DESC LIMIT 1") else { return nil }
    defer { sqlite3_finalize(st) }
    guard sqlite3_step(st) == SQLITE_ROW, int(st, 2) == nil else { return nil }
    return OpenSpan(id: text(st, 0)!, start: int(st, 1)!, title: text(st, 3) ?? "", activityId: text(st, 4), vowId: text(st, 5), target: int(st, 6).map { Int($0) })
  }

  func lastSpanEnd() -> (title: String, activityId: String?, end: Int64)? {
    guard let st = prepare("SELECT title, activity_id, end_ms FROM spans ORDER BY start_ms DESC, id DESC LIMIT 1") else { return nil }
    defer { sqlite3_finalize(st) }
    guard sqlite3_step(st) == SQLITE_ROW, let end = int(st, 2) else { return nil }
    return (text(st, 0) ?? "", text(st, 1), end)
  }

  func meta(_ key: String) -> String? {
    guard let st = prepare("SELECT value FROM meta WHERE key = ?", [key]) else { return nil }
    defer { sqlite3_finalize(st) }
    return sqlite3_step(st) == SQLITE_ROW ? text(st, 0) : nil
  }

  // -- writing (thread.dart's switchTo and stop, at "now") --

  /// Begin `activityId` now. Whatever was being done ends at this instant. Same activity already running: no change.
  @discardableResult func switchTo(_ activityId: String) throws -> ActivityRow {
    guard let a = activity(activityId) else { throw ThreadStoreError.notFound }
    let now = ThreadStore.nowMs
    try transaction {
      if let open = openSpan() {
        if open.activityId == a.id && open.vowId == nil { return }
        if open.start >= now {
          exec("DELETE FROM spans WHERE id = ?", [open.id]) // began this very instant: it never was
        } else {
          exec("UPDATE spans SET end_ms = ? WHERE id = ?", [now, open.id])
        }
      }
      exec("""
        INSERT INTO spans (id, start_ms, end_ms, title, kosha, sphere, quality, activity_id, target, rest, focus_id, focus)
        VALUES (?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, ["i\(UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: ""))", now, a.title, a.kosha, a.sphere, a.quality, a.id,
              a.minutes > 0 ? a.minutes : nil, a.rest, a.focusTitle == nil ? nil : a.focusId, a.focusTitle])
      exec("DELETE FROM meta WHERE key = 'measure.extend'")
    }
    return a
  }

  /// Stop now: what is being done ends, nothing begins.
  @discardableResult func stop() throws -> String {
    let now = ThreadStore.nowMs
    return try transaction {
      guard let open = openSpan() else { throw ThreadStoreError.nothingRunning }
      if now <= open.start {
        exec("DELETE FROM spans WHERE id = ?", [open.id])
      } else {
        exec("UPDATE spans SET end_ms = ? WHERE id = ?", [now, open.id])
      }
      exec("DELETE FROM meta WHERE key = 'measure.extend'")
      return open.title
    }
  }

  /// Back to the most recent other activity (or resume the last one after a stop).
  @discardableResult func previous() throws -> ActivityRow {
    let open = openSpan()
    let ids = recentActivityIds(limit: 6).filter { $0 != open?.activityId }
    guard let id = ids.first(where: { activity($0) != nil }) else { throw ThreadStoreError.nothingEarlier }
    return try switchTo(id)
  }
}

// MARK: - Notifications, mirrored from lib/domain/notice_plan.dart

enum NoticeMirror {
  static let measureId = "1001"
  static let idleId = "1002"

  private static func fmt(_ minutes: Int) -> String {
    if minutes < 60 { return "\(minutes) min" }
    let h = minutes / 60, r = minutes % 60
    return r == 0 ? "\(h) h" : "\(h) h \(r) min"
  }

  /// The keys flutter_local_notifications uses to recognise its own notifications (and route their actions to Dart).
  private static func userInfo(_ id: String, _ title: String) -> [String: Any] {
    ["NotificationId": Int(id)!, "title": title, "presentAlert": true, "presentSound": true, "presentBadge": false,
     "presentBanner": true, "presentList": true, "payload": "open:switch"]
  }

  static func sync(_ store: ThreadStore) {
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [measureId, idleId])
    center.removeDeliveredNotifications(withIdentifiers: [measureId, idleId])
    let now = ThreadStore.nowMs
    if let open = store.openSpan() {
      guard store.meta("settings.alerts") != "off", let t = open.target, t > 0 else { return }
      let at = open.start + Int64(t) * 60000
      guard at > now else { return }
      let c = UNMutableNotificationContent()
      c.title = "\(open.title): measure reached"
      c.body = "\(fmt(t)) on the thread. Keep going, switch, or stop."
      c.sound = .default
      c.categoryIdentifier = "kalachakra.measure"
      c.threadIdentifier = "kalachakra"
      c.userInfo = userInfo(measureId, c.title)
      if #available(iOS 15.0, *) { c.interruptionLevel = .timeSensitive }
      schedule(center, measureId, c, at: at, now: now)
    } else if let last = store.lastSpanEnd() {
      let idle = Int(store.meta("settings.idle") ?? "0") ?? 0
      guard idle > 0 else { return }
      let at = last.end + Int64(idle) * 60000
      guard at > now else { return }
      let c = UNMutableNotificationContent()
      c.title = "The thread is stopped"
      c.body = "Nothing has been on it for \(fmt(idle)). What are you doing now?"
      c.sound = .default
      c.categoryIdentifier = "kalachakra.idle"
      c.threadIdentifier = "kalachakra"
      c.userInfo = userInfo(idleId, c.title)
      schedule(center, idleId, c, at: at, now: now)
    }
  }

  private static func schedule(_ center: UNUserNotificationCenter, _ id: String, _ c: UNNotificationContent, at: Int64, now: Int64) {
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, Double(at - now) / 1000), repeats: false)
    center.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
  }
}

// MARK: - After an intent: tell Flutter, re-arm notifications

enum IntentEffects {
  static func afterChange(_ store: ThreadStore) {
    NoticeMirror.sync(store)
    DispatchQueue.main.async { KalachakraBridge.shared.reloadFlutter() }
  }
}

// MARK: - Entities

@available(iOS 16.0, *)
struct ActivityEntity: AppEntity, Identifiable {
  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Activity"
  static var defaultQuery = ActivityQuery()

  let id: String
  let title: String
  let subtitle: String

  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)")
  }

  init(_ a: ActivityRow) {
    id = a.id
    title = a.title
    let sheath = ["anna": "Body", "prana": "Energy", "manas": "Mind", "vijnana": "Intellect", "ananda": "Bliss"][a.kosha] ?? a.kosha
    subtitle = [sheath, a.focusTitle].compactMap { $0 }.joined(separator: " · ")
  }
}

@available(iOS 16.0, *)
struct ActivityQuery: EntityStringQuery {
  func entities(for identifiers: [String]) async throws -> [ActivityEntity] {
    let store = try ThreadStore()
    return identifiers.compactMap { store.activity($0) }.map(ActivityEntity.init)
  }

  func entities(matching string: String) async throws -> [ActivityEntity] {
    try ThreadStore().activities(matching: string).map(ActivityEntity.init)
  }

  /// Recent activities first, then the rest of the day's activities.
  func suggestedEntities() async throws -> [ActivityEntity] {
    let store = try ThreadStore()
    let all = store.activities()
    let recent = store.recentActivityIds(limit: 5).compactMap { id in all.first { $0.id == id } }
    let rest = all.filter { a in !recent.contains { $0.id == a.id } }
    return (recent + rest).map(ActivityEntity.init)
  }
}

// MARK: - Intents

@available(iOS 16.0, *)
struct SwitchActivityIntent: AppIntent {
  static var title: LocalizedStringResource = "Switch activity"
  static var description = IntentDescription("Begin an activity on the thread now. Whatever was running ends at this instant.")

  @Parameter(title: "Activity", requestValueDialog: "What are you doing now?")
  var activity: ActivityEntity

  static var parameterSummary: some ParameterSummary { Summary("Switch to \(\.$activity)") }

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let store = try ThreadStore()
    let a = try store.switchTo(activity.id)
    IntentEffects.afterChange(store)
    return .result(dialog: "Now: \(a.title).")
  }
}

@available(iOS 16.0, *)
struct StopThreadIntent: AppIntent {
  static var title: LocalizedStringResource = "Stop the thread"
  static var description = IntentDescription("End what is running now. The time until you start again stays untracked.")

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let store = try ThreadStore()
    let title = try store.stop()
    IntentEffects.afterChange(store)
    return .result(dialog: "Stopped \(title).")
  }
}

@available(iOS 16.0, *)
struct ResumePreviousIntent: AppIntent {
  static var title: LocalizedStringResource = "Back to previous activity"
  static var description = IntentDescription("Switch back to what you were doing before, or resume after a stop.")

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let store = try ThreadStore()
    let a = try store.previous()
    IntentEffects.afterChange(store)
    return .result(dialog: "Now: \(a.title).")
  }
}

@available(iOS 16.0, *)
struct CurrentActivityIntent: AppIntent {
  static var title: LocalizedStringResource = "What am I doing"
  static var description = IntentDescription("Says what is on the thread now and for how long. Returns its title.")

  func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
    let store = try ThreadStore()
    guard let open = store.openSpan() else {
      return .result(value: "", dialog: "The thread is stopped.")
    }
    let minutes = Int((ThreadStore.nowMs - open.start) / 60000)
    let spent = minutes < 60 ? "\(minutes) minutes" : "\(minutes / 60) h \(minutes % 60) min"
    return .result(value: open.title, dialog: "\(open.title), for \(spent).")
  }
}

@available(iOS 16.0, *)
struct OpenSwitcherIntent: AppIntent {
  static var title: LocalizedStringResource = "Open the switcher"
  static var description = IntentDescription("Open Kālacakra on the list of activities.")
  static var openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult {
    KalachakraBridge.shared.deliver(command: "open:switch")
    return .result()
  }
}

@available(iOS 16.0, *)
struct KalachakraShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: SwitchActivityIntent(),
      phrases: ["Switch in \(.applicationName)", "Switch activity in \(.applicationName)", "Start \(\.$activity) in \(.applicationName)"],
      shortTitle: "Switch activity",
      systemImageName: "arrow.left.arrow.right"
    )
    AppShortcut(
      intent: StopThreadIntent(),
      phrases: ["Stop \(.applicationName)", "Stop the thread in \(.applicationName)"],
      shortTitle: "Stop",
      systemImageName: "stop.circle"
    )
    AppShortcut(
      intent: ResumePreviousIntent(),
      phrases: ["Back to previous in \(.applicationName)", "Resume \(.applicationName)"],
      shortTitle: "Back to previous",
      systemImageName: "arrow.uturn.backward"
    )
    AppShortcut(
      intent: CurrentActivityIntent(),
      phrases: ["What am I doing in \(.applicationName)", "What's running in \(.applicationName)"],
      shortTitle: "What am I doing",
      systemImageName: "clock"
    )
  }
}
