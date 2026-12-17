import Observation
import Foundation
import NotchRouterCore

enum ActivityGroup: String, CaseIterable, Identifiable {
  case active
  case attentionRequired = "attention_required"
  case completed

  var id: String { rawValue }
}

extension ActivityState {
  var activityGroup: ActivityGroup {
    switch self {
    case .queued, .running:
      .active
    case .needsApproval, .limited:
      .attentionRequired
    case .stale, .succeeded, .failed, .cancelled:
      .completed
    }
  }
}

@MainActor
@Observable
final class ActivityStore {
  static let expiryCheckInterval: TimeInterval = 30
  static let retentionPreferenceKey = "activityRetentionLimit"
  static let defaultRetentionLimit = 30
  static let availableRetentionLimits = [10, 30, 50, 100]

  private(set) var activities: [AIActivity] = []
  private(set) var retentionLimit: Int

  /// When the app received each recent success, by activity ID. A finished
  /// activity leaves the active list, so the glyph that shows its success is
  /// usually created after the event; this lets it still mark the moment.
  /// Arrival time, not the event's own timestamp, which integrations may
  /// backdate. Entries older than `successMemory` are dropped on each ingest.
  private(set) var recentSuccesses: [String: Date] = [:]
  static let successMemory: TimeInterval = 60

  var onIngest: ((AIActivity) -> Void)?

  private let historyWriter: HistoryWriter<[AIActivity]>
  private let storageURL: URL
  private let expiryWindow: TimeInterval
  private let dateProvider: () -> Date
  private let defaults: UserDefaults

  init(
    storageURL: URL = AppPaths.activitiesFile,
    expiryWindow: TimeInterval = ActivityLiveness.defaultExpiryWindow,
    dateProvider: @escaping () -> Date = Date.init,
    defaults: UserDefaults = .standard
  ) {
    self.storageURL = storageURL
    historyWriter = HistoryWriter(storageURL: storageURL)
    self.expiryWindow = max(0, expiryWindow)
    self.dateProvider = dateProvider
    self.defaults = defaults
    retentionLimit = Self.normalizedRetentionLimit(
      defaults.integer(forKey: Self.retentionPreferenceKey)
    )
    secureStoragePermissions()
    load()
    if trimActivitiesIfNeeded() {
      persist()
    }
    expireStaleActivities()
  }

  var currentActivity: AIActivity? {
    activities.first(where: { $0.state == .needsApproval })
      ?? activities.first(where: { !$0.state.isTerminal })
      ?? activities.first
  }

  var activeActivity: AIActivity? {
    activities.first(where: { $0.state == .needsApproval })
      ?? activities.first(where: { !$0.state.isTerminal })
  }

  var activeCount: Int {
    activities.count { $0.state.activityGroup == .active }
  }

  func count(in group: ActivityGroup) -> Int {
    activities.count { $0.state.activityGroup == group }
  }

  func activities(
    in group: ActivityGroup,
    matching query: String = ""
  ) -> [AIActivity] {
    let terms = query
      .split(whereSeparator: \Character.isWhitespace)
      .map(String.init)

    return activities.filter { activity in
      guard activity.state.activityGroup == group else { return false }
      guard !terms.isEmpty else { return true }

      let searchableText = [
        activity.id,
        activity.source,
        activity.title,
        activity.workspace ?? "",
        activity.message ?? "",
        activity.state.rawValue.replacingOccurrences(of: "_", with: " "),
        activity.state.activityGroup.rawValue.replacingOccurrences(of: "_", with: " "),
      ].joined(separator: " ")

      return terms.allSatisfy(searchableText.localizedCaseInsensitiveContains)
    }
  }

  @discardableResult
  func ingest(_ unvalidatedEvent: ActivityEventRequest) throws -> AIActivity {
    let event = try unvalidatedEvent.validated()
    let now = dateProvider()

    let activity: AIActivity
    let hasVisibleChanges: Bool
    let previousState = activities.first(where: { $0.id == event.activityID })?.state
    if let index = activities.firstIndex(where: { $0.id == event.activityID }) {
      hasVisibleChanges = activities[index].apply(event, now: now)
      activity = activities[index]
    } else {
      activity = AIActivity(event: event, now: now)
      activities.append(activity)
      hasVisibleChanges = true
    }

    recordSuccess(of: activity, previousState: previousState, at: now)
    sortActivities()
    trimActivitiesIfNeeded()
    persist()
    if hasVisibleChanges {
      onIngest?(activity)
    }
    return activity
  }

  @discardableResult
  func expireStaleActivities(at expirationDate: Date? = nil) -> Bool {
    let now = expirationDate ?? dateProvider()
    var updatedActivities = activities
    var didExpire = false
    for index in updatedActivities.indices {
      didExpire =
        updatedActivities[index].expireIfNeeded(
          at: now,
          after: expiryWindow
        ) || didExpire
    }
    guard didExpire else { return false }
    activities = updatedActivities
    sortActivities()
    persist()
    return true
  }

  private func recordSuccess(of activity: AIActivity, previousState: ActivityState?, at now: Date) {
    var successes = recentSuccesses.filter { now.timeIntervalSince($0.value) < Self.successMemory }
    if activity.state == .succeeded, previousState != .succeeded {
      successes[activity.id] = now
    }
    // Assign only on a change: every glyph reads this through the environment.
    if successes != recentSuccesses {
      recentSuccesses = successes
    }
  }

  func dismiss(_ id: String) {
    recentSuccesses[id] = nil
    activities.removeAll { $0.id == id }
    persist()
  }

  func clearFinished() {
    activities.removeAll { $0.state.isTerminal }
    persist()
  }

  func setRetentionLimit(_ limit: Int) {
    let normalized = Self.normalizedRetentionLimit(limit)
    guard normalized != retentionLimit else { return }
    retentionLimit = normalized
    defaults.set(normalized, forKey: Self.retentionPreferenceKey)
    trimActivitiesIfNeeded()
    persist()
  }

  private func load() {
    do {
      let data = try Data(contentsOf: storageURL)
      activities = try ActivityCoding.makeDecoder().decode(
        [AIActivity].self,
        from: data
      )
      sortActivities()
    } catch CocoaError.fileReadNoSuchFile {
      activities = []
    } catch {
      activities = []
      NSLog("NotchRouter could not read its activity history: \(error)")
    }
  }

  private func sortActivities() {
    activities.sort { lhs, rhs in
      let lhsPriority = priority(of: lhs.state)
      let rhsPriority = priority(of: rhs.state)
      if lhsPriority != rhsPriority {
        return lhsPriority < rhsPriority
      }
      return lhs.updatedAt > rhs.updatedAt
    }
  }

  /// A limited agent is listed with attention items but sorts after work in
  /// progress, so the closed notch keeps showing what is still running.
  private func priority(of state: ActivityState) -> Int {
    switch state {
    case .needsApproval: 0
    case .queued, .running: 1
    case .limited: 2
    case .stale, .succeeded, .failed, .cancelled: 3
    }
  }

  private func persist() {
    historyWriter.submit(activities)
  }

  func flushPersistence() async {
    await historyWriter.flush()
  }

  private func secureStoragePermissions() {
    do {
      try preparePrivateStorageDirectory()
      if FileManager.default.fileExists(atPath: storageURL.path) {
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o600],
          ofItemAtPath: storageURL.path
        )
      }
    } catch {
      NSLog("NotchRouter could not secure its activity history: \(error)")
    }
  }

  private func preparePrivateStorageDirectory() throws {
    let directoryURL = storageURL.deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: directoryURL,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o700],
      ofItemAtPath: directoryURL.path
    )
  }

  @discardableResult
  private func trimActivitiesIfNeeded() -> Bool {
    guard activities.count > retentionLimit else { return false }
    activities.removeLast(activities.count - retentionLimit)
    return true
  }

  private static func normalizedRetentionLimit(_ value: Int) -> Int {
    guard value > 0 else { return defaultRetentionLimit }
    return min(max(value, 1), 200)
  }
}
