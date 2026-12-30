import AppKit
import CapyBarCore
import Observation
import notify

/// This preference belongs to the user, not the lifetime of a MenuBarAgent item.
/// Only an explicit confirmation here opts into maintenance. A legacy hidden
/// entry is displayed as such but does not by itself authorize background writes.
@MainActor @Observable final class IndicatorKeeper {
  typealias Reply = @MainActor @Sendable (Bool?) -> Void
  typealias Probe = @MainActor (@escaping Reply) -> Void
  let choice: IndicatorChoice
  private let prefs: Preferences
  private let clock: any OneShotScheduler
  private let probe: Probe
  private let notificationName: String?
  @ObservationIgnored private var activityToken: Int32?
  @ObservationIgnored private var activityObserver: NSObjectProtocol?
  private(set) var wanted: Bool
  private(set) var listedHidden: Bool?
  private(set) var warning: String?
  var displayed: Bool { wanted || listedHidden == true }

  @ObservationIgnored private var allowed = false
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var pending: ScheduledAction?
  @ObservationIgnored private var transitionChecks: [ScheduledAction] = []
  @ObservationIgnored private var fallback: ScheduledAction?
  @ObservationIgnored private var inFlight = false
  @ObservationIgnored private var repaired = false
  @ObservationIgnored private var attempts = 0
  @ObservationIgnored private var budgetReset: ScheduledAction?
  @ObservationIgnored private var settling = false

  init(
    prefs: Preferences, store: any AllowListStore, clock: any OneShotScheduler = TaskScheduler(),
    notificationName: String? = nil, probe: @escaping Probe = IndicatorKeeper.checkSlot
  ) {
    self.prefs = prefs
    choice = IndicatorChoice(store: store)
    wanted = prefs.hidesIndicator
    self.clock = clock
    self.probe = probe
    self.notificationName = notificationName
  }

  static func checkSlot(_ reply: @escaping Reply) {
    let agents = NSRunningApplication.runningApplications(
      withBundleIdentifier: TrackedApplications.indicatorID
    )
    .filter { !$0.isTerminated }
    guard agents.count == 1, let agent = agents.first else {
      reply(nil)
      return
    }
    let pid = agent.processIdentifier
    Task {
      let visible = await Task.detached(priority: .utility) {
        MenuBarScanner.agentSlotPIDs()?.contains(pid)
      }.value
      reply(agent.isTerminated ? nil : visible)
    }
  }

  func refresh() {
    listedHidden = choice.hidden
    if wanted { changed() }
  }

  func select(_ hide: Bool) {
    cancel()
    // A request to show must cancel pending hides even if access was lost.
    wanted = false
    prefs.hidesIndicator = false
    guard !hide || allowed, choice.setHidden(hide) else {
      listedHidden = choice.hidden
      warning = "未能确认菜单栏修改，请检查列表授权后重试。"
      return
    }
    warning = nil
    listedHidden = hide
    wanted = hide
    prefs.hidesIndicator = hide
    if hide {
      observePresentation()
      arm(after: .seconds(2))
    }
  }

  func setAllowed(_ value: Bool) {
    guard allowed != value else { return }
    allowed = value
    cancel()
    if value && wanted {
      observePresentation()
      changed()
    }
  }

  // Treat a change as a hint to recheck, never as a command to write.
  // No app names, activity contents, permissions or notification payloads are read.
  private func observePresentation() {
    guard let name = notificationName else { return }
    var token: Int32 = 0
    if notify_register_dispatch(
      name, &token, .main,
      { [weak self] _ in
        MainActor.assumeIsolated { self?.presentationChanged() }
      }) == NOTIFY_STATUS_OK
    {
      activityToken = token
    }
    activityObserver = DistributedNotificationCenter.default().addObserver(
      forName: Notification.Name(name), object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.presentationChanged() }
    }
  }

  private func cancel() {
    if let activityToken {
      notify_cancel(activityToken)
      self.activityToken = nil
    }
    if let activityObserver {
      DistributedNotificationCenter.default().removeObserver(activityObserver)
      self.activityObserver = nil
    }
    generation += 1
    for action in transitionChecks { action.cancel() }
    transitionChecks.removeAll()
    pending?.cancel()
    fallback?.cancel()
    budgetReset?.cancel()
    pending = nil
    fallback = nil
    budgetReset = nil
    attempts = 0
    inFlight = false
    repaired = false
    settling = false
  }

  /// Turning off a single app's Live Activity changes the presentation while
  /// its process stays alive. The preference notification can arrive before
  /// the new status item, even when the menu bar list never changes.
  func presentationChanged() {
    guard allowed, wanted else { return }
    for action in transitionChecks { action.cancel() }
    transitionChecks = [Duration.milliseconds(200), .milliseconds(1200), .seconds(3)].map { delay in
      clock.schedule(after: delay) { [weak self] in
        guard let self, allowed, wanted, !inFlight, !settling, pending == nil else { return }
        fallback?.cancel()
        fallback = nil
        inspect(confirm: false)
      }
    }
  }

  /// Coalesce file writes, app exits, session and menu bar changes.
  func changed() {
    guard wanted, allowed, !inFlight, !settling, pending == nil else { return }
    arm(after: .milliseconds(350))
  }

  private func arm(after delay: Duration, confirm: Bool = false) {
    guard wanted, allowed else { return }
    pending?.cancel()
    fallback?.cancel()
    fallback = nil
    pending = clock.schedule(after: delay) { [weak self] in
      guard let self else { return }
      pending = nil
      settling = false
      inspect(confirm: confirm)
    }
  }

  // Some macOS builds recreate the item without changing the preferences file.
  // Only when opted in, use a slow fallback for these silent changes.
  private func idle() {
    guard wanted, allowed, fallback == nil else { return }
    fallback = clock.schedule(after: .seconds(8)) { [weak self] in
      guard let self else { return }
      fallback = nil
      inspect(confirm: false)
    }
  }

  private func inspect(confirm: Bool) {
    guard wanted, allowed, !inFlight else { return }
    listedHidden = choice.hidden
    guard let listedHidden else {
      warning = "暂时无法读取菜单栏列表。"
      idle()
      return
    }
    if !listedHidden {
      guard takeAttempt() else {
        idle()
        return
      }
      applyHide()
      return
    }
    let token = generation
    inFlight = true
    probe { [weak self] present in
      guard let self, token == generation, inFlight else { return }
      inFlight = false
      guard let present else {
        idle()
        return
      }
      if !present {
        repaired = false
        warning = nil
        idle()
      } else if repaired {
        warning = "图标仍在显示，已停止重复修改。请稍后重试。"
        idle()
      } else if !confirm {
        arm(after: .milliseconds(600), confirm: true)
      } else {
        // Two independent sightings with a hidden list entry. Replay the
        // user's show/hide once, rereading the full list on both transitions.
        guard choice.hidden == true, takeAttempt(), choice.setHidden(false) else {
          idle()
          return
        }
        repaired = true
        settling = true
        pending = clock.schedule(after: .milliseconds(350)) { [weak self] in
          guard let self, wanted, allowed else { return }
          pending = nil
          settling = false
          applyHide()
        }
      }
    }
  }

  private func takeAttempt() -> Bool {
    guard attempts < 3 else {
      warning = "系统反复重建图标，已暂缓重试。"
      return false
    }
    attempts += 1
    if budgetReset == nil {
      budgetReset = clock.schedule(after: .seconds(30)) { [weak self] in
        self?.attempts = 0
        self?.budgetReset = nil
      }
    }
    return true
  }

  private func applyHide() {
    if choice.setHidden(true) {
      listedHidden = true
      warning = nil
      settling = true
      arm(after: .seconds(2))
    } else {
      listedHidden = choice.hidden
      warning = "菜单栏未接受修改，稍后会重试。"
      idle()
    }
  }
}
