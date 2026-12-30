import CapyBarCore
import Foundation
import notify

@MainActor private final class MockIndicatorSlot {
  var present: Bool? = false
  var reads = 0
  func probe(_ reply: @escaping IndicatorKeeper.Reply) {
    reads += 1
    reply(present)
  }
}

@MainActor func indicatorKeeperTests() {
  section("Indicator refresh after Live Activity (fake menu bar and virtual clock)")
  let id = TrackedApplications.indicatorID
  func fixture(_ hidden: Bool = false) -> FakeAllowListStore {
    FakeAllowListStore(
      rawList([(bundleKey("test.peer"), listEntry(true)), (bundleKey(id), listEntry(!hidden))]))
  }
  withTestDefaults { _, prefs in
    let store = fixture(true)
    let clock = ManualClock()
    let slot = MockIndicatorSlot()
    let keeper = IndicatorKeeper(prefs: prefs, store: store, clock: clock, probe: slot.probe)
    keeper.setAllowed(true)
    keeper.refresh()
    keeper.changed()
    clock.advance(by: .seconds(16))
    check(
      keeper.displayed && !keeper.wanted && slot.reads == 0 && store.writes == 0,
      "Legacy value alone does not opt in")
    keeper.select(false)
    keeper.select(true)
    check(
      keeper.wanted && prefs.hidesIndicator && store.isAllowed(id) == false,
      "Confirmation persists user choice")
    clock.advance(by: .seconds(3))
    let baseline = store.writes
    store.set(id, allowed: true)
    for _ in 0..<50 { keeper.changed() }
    clock.advance(by: .milliseconds(400))
    check(
      store.writes == baseline + 1 && store.isAllowed(id) == false,
      "Newly registered item is hidden in one write")
    keeper.changed()
    clock.advance(by: .seconds(3))
    check(store.writes == baseline + 1, "Own write does not loop")
    store.remove(id)
    store.set("test.peer", allowed: false)
    keeper.changed()
    clock.advance(by: .seconds(3))
    check(
      store.isAllowed(id) == false && store.isAllowed("test.peer") == false,
      "Missing entry restored, other app unchanged")
    let start = store.writes
    slot.present = true
    keeper.changed()
    clock.advance(by: .milliseconds(500))
    slot.present = false
    clock.advance(by: .seconds(1))
    check(store.writes == start, "Transient slot ignored")
    slot.present = true
    clock.advance(by: .seconds(9))
    check(
      store.writes == start + 2 && store.isAllowed(id) == false,
      "Silent visible slot with stale list repaired")
    clock.advance(by: .seconds(42))
    check(
      store.writes == start + 2 && keeper.warning != nil,
      "Persistent slot never causes a write loop")
    slot.present = false
    keeper.changed()
    clock.advance(by: .seconds(1))
    check(keeper.warning == nil, "Recovery clears warning")
    slot.present = nil
    keeper.changed()
    clock.advance(by: .seconds(10))
    check(store.writes == start + 2, "Unknown slot status never causes a flip")
    slot.present = true
    keeper.changed()
    clock.advance(by: .seconds(1))
    check(store.isAllowed(id) == true, "Stale slot refresh began")
    keeper.select(false)
    clock.advance(by: .seconds(40))
    check(
      !prefs.hidesIndicator && !keeper.displayed && store.isAllowed(id) == true,
      "Off cancels delayed hide")
    let finalReads = slot.reads
    keeper.changed()
    clock.advance(by: .seconds(20))
    check(slot.reads == finalReads, "Off stops all fallback checks")
  }
  withTestDefaults { _, prefs in
    let store = fixture()
    let clock = ManualClock()
    prefs.hidesIndicator = true
    var late: IndicatorKeeper.Reply?
    let keeper = IndicatorKeeper(prefs: prefs, store: store, clock: clock) { reply in late = reply }
    keeper.setAllowed(true)
    clock.advance(by: .seconds(3))
    check(keeper.wanted && store.isAllowed(id) == false, "Startup reuses confirmed intent")
    keeper.setAllowed(false)
    late?(true)
    store.set(id, allowed: true)
    keeper.changed()
    clock.advance(by: .seconds(12))
    check(store.isAllowed(id) == true && store.writes == 1, "Revocation invalidates callbacks")
    store.access = .needsGrant
    keeper.setAllowed(true)
    clock.advance(by: .seconds(10))
    check(store.writes == 1 && keeper.warning != nil, "Cannot write ungranted list")
    store.access = .granted
    keeper.changed()
    clock.advance(by: .seconds(1))
    check(store.isAllowed(id) == false, "Regrant recovers")
    keeper.select(false)
    store.failWrites = true
    keeper.select(true)
    check(
      !keeper.wanted && !prefs.hidesIndicator && keeper.warning != nil, "Failed opt-in is not saved"
    )
  }
  withTestDefaults { _, prefs in
    let store = fixture()
    let clock = ManualClock()
    let keeper = IndicatorKeeper(prefs: prefs, store: store, clock: clock) { $0(false) }
    keeper.setAllowed(true)
    keeper.select(true)
    for _ in 0..<6 {
      store.set(id, allowed: true)
      keeper.changed()
      clock.advance(by: .seconds(3))
    }
    check(
      store.writes == 4 && keeper.warning != nil, "Bounded writes when the system repeatedly resets"
    )
    clock.advance(by: .seconds(24))
    check(store.isAllowed(id) == false, "Recovery after cooldown")
  }
  section("Turn off per-app Live Activity while protection access is still in use")
  withTestDefaults { _, prefs in
    let store = fixture(true)
    let clock = ManualClock()
    let slot = MockIndicatorSlot()
    let keeper = IndicatorKeeper(prefs: prefs, store: store, clock: clock, probe: slot.probe)
    keeper.setAllowed(true)
    keeper.select(true)
    clock.advance(by: .seconds(3))
    let initial = store.writes
    // System Settings posts a preference change first. The app stays running.
    keeper.presentationChanged()  // settings event
    clock.advance(by: .milliseconds(800))
    // The white item returns after the transition, without a list file change.
    slot.present = true
    clock.advance(by: .seconds(3))
    check(
      store.writes == initial + 2 && store.isAllowed(id) == false,
      "Delayed white item after per-app Live Activity off is corrected within 3s")
    check(store.isAllowed("test.peer") == true, "No unrelated app is touched")
  }
  withTestDefaults { _, prefs in
    let store = fixture(true)
    let clock = ManualClock()
    let slot = MockIndicatorSlot()
    let keeper = IndicatorKeeper(prefs: prefs, store: store, clock: clock, probe: slot.probe)
    keeper.setAllowed(true)
    keeper.select(true)
    for _ in 0..<25 { keeper.presentationChanged() }
    clock.advance(by: .milliseconds(2500))
    check(slot.reads <= 4 && store.writes == 0, "Settings notifications alone cannot cause a write")
    store.set(id, allowed: true)
    clock.advance(by: .milliseconds(600))
    check(
      store.isAllowed(id) == false && store.writes == 1,
      "Late list change after transition is covered")
    keeper.presentationChanged()
    keeper.select(false)
    let baseline = store.writes
    slot.present = true
    clock.advance(by: .seconds(20))
    check(
      store.writes == baseline && store.isAllowed(id) == true,
      "User off cancels all queued transition checks")
    keeper.setAllowed(false)
  }
  withTestDefaults { _, prefs in
    let store = fixture(true)
    let clock = ManualClock()
    let slot = MockIndicatorSlot()
    // Exercise actual notify dispatch with a process-local test name only.
    let localName = "self.NotchShelf.test." + UUID().uuidString
    let keeper = IndicatorKeeper(
      prefs: prefs, store: store, clock: clock, notificationName: localName, probe: slot.probe)
    keeper.setAllowed(true)
    keeper.select(true)
    clock.advance(by: .seconds(3))
    let baseline = slot.reads
    check(notify_post(localName) == NOTIFY_STATUS_OK, "Local test signal posted")
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    clock.advance(by: .milliseconds(300))
    check(
      slot.reads == baseline + 1 && store.writes == 0, "Read-only signal reaches opted-in keeper")
    keeper.setAllowed(false)
    slot.present = true
    notify_post(localName)
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    clock.advance(by: .seconds(12))
    check(slot.reads == baseline + 1 && store.writes == 0, "No work after listener is detached")
  }
}
