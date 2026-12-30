import AppKit
import CapyBarCore
import SwiftUI

@MainActor final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private let engine = CubbyController()
  private let prefs = Prefs()
  private var window: NSWindow?
  private let shelf = Shelf()
  private let notch = NotchPanel()
  private var panelOpen: Bool { notch.expanded || shelf.isVisible }
  private var panelBounds: NSRect { notch.expanded ? notch.interactiveFrame : shelf.frame }
  private var trigger: NSStatusItem?
  private var pins: [Metric: NSStatusItem] = [:]
  private var monitors: [Any] = []
  private var signals: [DispatchSourceSignal] = []
  private var hotRect = NSRect.zero
  private var notchDisplay: NSScreen?
  private var pending: DispatchWorkItem?
  private var lastInside = false
  private var guardUntil = Date.distantPast
  private var anchor: NSRect?
  private var panelDisplay: NSScreen?
  private var trackingMenu = false
  private var quitting = false

  func applicationDidFinishLaunching(_ notification: Notification) {
    if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
      let icon = NSImage(contentsOf: url)
    {
      NSApp.applicationIconImage = icon
    }
    prefs.changed = { [weak self] in self?.configure() }
    prefs.preview = { [weak self] in self?.show(preview: true) }
    prefs.monitor.change = { [weak self] in self?.updatePins() }
    engine.closePanel = { [weak self] in self?.hide() }
    engine.reopenPanel = { [weak self] in self?.settings() }
    engine.showPanel = { [weak self] in self?.show(preview: true) }
    engine.onTrustGranted = { [weak self] in self?.engine.refreshItems() }
    engine.showMenuCopy = { [weak self] entries, request, choose in
      guard let self else { return }
      self.trackingMenu = true
      let menu = self.menu(entries, choose)
      menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
      self.trackingMenu = false
      self.engine.menuCopyClosed(request)
      self.hide()
    }
    shelf.options = { [weak self] in self?.settings() }
    shelf.refresh = { [weak self] in
      self?.engine.refreshItems()
      self?.render()
    }
    shelf.clickItem = { [weak self] item, right in
      guard let self, self.engine.acceptsOpen else { return }
      self.engine.open(item, secondary: right)
    }
    notch.options = shelf.options
    notch.refresh = shelf.refresh
    notch.clickItem = shelf.clickItem
    engine.start()
    prefs.conflict = engine.conflictingManager
    configure()
    observeItems()
    prefs.monitor.reschedule()
    let ws = NSWorkspace.shared.notificationCenter
    ws.addObserver(
      self, selector: #selector(sleeping), name: NSWorkspace.willSleepNotification, object: nil)
    ws.addObserver(
      self, selector: #selector(waking), name: NSWorkspace.didWakeNotification, object: nil)
    for name in [
      NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
    ] {
      ws.addObserver(self, selector: #selector(otherApp(_:)), name: name, object: nil)
    }
    for sig in [SIGTERM, SIGINT, SIGHUP] {
      signal(sig, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
      source.setEventHandler { NSApp.terminate(nil) }
      source.resume()
      signals.append(source)
    }
    if !UserDefaults.standard.bool(forKey: "hasLaunched") || engine.listAccessLost
      || !engine.isReady || CommandLine.arguments.contains("--settings")
    {
      UserDefaults.standard.set(true, forKey: "hasLaunched")
      settings()
    }
  }
  @objc private func otherApp(_ note: Notification) {
    guard
      (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
        .bundleIdentifier == "com.stonerl.Thaw"
    else { return }
    prefs.conflict = engine.conflictingManager
    engine.refreshItems()
  }
  @objc private func sleeping() {
    hide(immediate: true)
    prefs.monitor.sleeping = true
  }
  @objc private func waking() {
    configure()
    prefs.monitor.sleeping = false
  }
  func applicationDidChangeScreenParameters(_ notification: Notification) { configure() }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    settings()
    return false
  }
  func applicationDidBecomeActive(_ notification: Notification) {
    guard window?.isVisible == true else { return }
    prefs.login = LoginItem.status
    prefs.syncSpace()
    engine.refreshItems()
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard !quitting else { return .terminateNow }
    quitting = true
    hide(immediate: true)
    let restored = engine.prepareToQuit()
    if !restored && !engine.isPoweringOff {
      let a = NSAlert()
      a.messageText = "有图标未能恢复"
      a.informativeText = "请在系统设置的「菜单栏」里重新打开对应应用的开关。"
      a.addButton(withTitle: "打开菜单栏设置")
      a.addButton(withTitle: "退出")
      if a.runModal() == .alertFirstButtonReturn { engine.openMenuBarSettings() }
    }
    let check = engine.iconsToCheck
    if !restored || engine.isPoweringOff || check.isEmpty { return .terminateNow }
    Task { @MainActor in
      let missing = await engine.iconsNotBack(check)
      if !missing.isEmpty {
        let alert = NSAlert()
        alert.messageText = "系统菜单栏尚未恢复全部图标"
        alert.informativeText = "可在系统设置的「菜单栏」中检查这些应用，或重开对应应用。"
        alert.addButton(withTitle: "打开菜单栏设置")
        alert.addButton(withTitle: "退出")
        if alert.runModal() == .alertFirstButtonReturn { engine.openMenuBarSettings() }
      }
      NSApp.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
  func applicationWillTerminate(_ notification: Notification) {
    monitors.forEach(NSEvent.removeMonitor)
    engine.stop()
  }
  private func configure() {
    hide(immediate: true)
    notchDisplay = NSScreen.screens.first {
      $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil
    }
    prefs.hasNotch = notchDisplay != nil
    let useButton = prefs.button || !prefs.hasNotch
    if useButton, trigger == nil {
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
      item.autosaveName = "NotchShelfPanel"
      item.button?.image = symbol("chevron.down.circle", 15)
      item.button?.toolTip = "NotchShelf · 右键打开设置"
      item.button?.target = self
      item.button?.action = #selector(buttonClicked)
      item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
      trigger = item
    } else if !useButton, let item = trigger {
      NSStatusBar.system.removeStatusItem(item)
      trigger = nil
    }
    hotRect = .zero
    if !useButton, let d = notchDisplay {
      let x = d.auxiliaryTopLeftArea?.maxX ?? d.frame.midX - 80
      let end = d.auxiliaryTopRightArea?.minX ?? d.frame.midX + 80
      let h = d.safeAreaInsets.top
      hotRect = NSMakeRect(x, d.frame.maxY - h, end - x, h)
    }
    monitors.forEach(NSEvent.removeMonitor)
    monitors.removeAll()
    var mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
    if !useButton { mask.insert(.mouseMoved) }
    if let m = NSEvent.addGlobalMonitorForEvents(
      matching: mask,
      handler: { [weak self] event in
        let moved = event.type == .mouseMoved
        MainActor.assumeIsolated { self?.event(moved) }
      })
    {
      monitors.append(m)
    }
    if let m = NSEvent.addLocalMonitorForEvents(
      matching: mask.union(.keyDown),
      handler: { [weak self] event in
        let key = event.type == .keyDown
        let escape = key && event.keyCode == 53
        let shortcut =
          key && event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
          ? event.charactersIgnoringModifiers : nil
        let moved = event.type == .mouseMoved
        let consumed = MainActor.assumeIsolated {
          if escape, self?.panelOpen == true {
            self?.hide()
            return true
          }
          if shortcut == "w", self?.window?.isKeyWindow == true {
            self?.window?.performClose(nil)
            return true
          }
          if shortcut == "q", self?.window?.isKeyWindow == true {
            NSApp.terminate(nil)
            return true
          }
          if !key { self?.event(moved) }
          return false
        }
        return consumed ? nil : event
      })
    {
      monitors.append(m)
    }
  }
  private func event(_ moved: Bool) {
    guard !trackingMenu, !quitting else { return }
    let point = NSEvent.mouseLocation
    if !moved {
      if panelOpen && !panelBounds.contains(point) && !(anchor?.contains(point) ?? false) {
        hide()
      } else if !panelOpen {
        pending?.cancel()
        lastInside = false
        notch.dismiss()
      }
      return
    }
    guard let display = notchDisplay, trigger == nil else { return }
    if panelOpen {
      let inside = panelBounds.insetBy(dx: -3, dy: -4).contains(point)
      guard lastInside != inside else { return }
      lastInside = inside
      pending?.cancel()
      if !inside { closeLater() }
      return
    }
    guard !engine.isChoosingListFile else { return }
    let target = NotchTarget.at(point, in: hotRect)
    if target.strength > 0 || notch.isVisible {
      notch.approach(target, cutout: hotRect, count: engine.panelEntries.count, on: display)
    }
    guard lastInside != target.inside else { return }
    lastInside = target.inside
    pending?.cancel()
    if target.inside {
      schedule(NotchTarget.dwell) { app in
        guard app.trigger == nil, !app.engine.isChoosingListFile,
          NotchTarget.at(NSEvent.mouseLocation, in: app.hotRect).inside
        else {
          app.lastInside = false
          return
        }
        app.show()
      }
    }
  }
  private func schedule(_ delay: Double, _ action: @escaping @MainActor (Application) -> Void) {
    let job = DispatchWorkItem { [weak self] in if let self { action(self) } }
    pending = job
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
  }
  private func closeLater() {
    schedule(max(0.32, guardUntil.timeIntervalSinceNow)) { app in
      guard
        app.panelOpen
          && !app.panelBounds.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
      else { return }
      if app.engine.menuCopySession != nil || app.trackingMenu {
        app.closeLater()
      } else {
        app.hide()
      }
    }
  }
  @objc private func buttonClicked() {
    if NSApp.currentEvent?.type == .rightMouseUp
      || NSApp.currentEvent?.modifierFlags.contains(.control) == true
    {
      settings()
    } else if shelf.isVisible {
      hide()
    } else {
      show()
    }
  }
  private func observeItems() {
    withObservationTracking {
      _ = engine.panelEntries
      _ = engine.isReady
      _ = engine.notes.report
      _ = engine.isPaused
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        if self.panelOpen { self.render() }
        self.observeItems()
      }
    }
  }
  private func render() {
    guard let display = panelDisplay else { return }
    if anchor == nil {
      var status: String?
      if prefs.conflict {
        status = "请先退出 Thaw"
      } else if !engine.isReady || !engine.canHide {
        status = "请在设置中授权"
      } else if engine.isPaused {
        status = "折叠已暂停"
      } else if let error = engine.notes.report {
        status = error.text
      }
      notch.present(engine.panelEntries, status: status, cutout: hotRect, on: display)
      return
    }
    shelf.position(display, count: engine.panelEntries.count, anchor: anchor)
    shelf.showItems(engine.panelEntries)
    if prefs.conflict {
      shelf.status("请先退出 Thaw，避免同时管理图标")
    } else if !engine.isReady || !engine.canHide {
      shelf.status("点右上角的设置按钮，启用图标管理")
    } else if engine.isPaused {
      shelf.status("已暂停折叠，可在设置中恢复")
    } else if let error = engine.notes.report {
      shelf.status(error.text)
    }
  }
  private func show(preview: Bool = false) {
    pending?.cancel()
    let pointer = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
    if trigger == nil {
      panelDisplay = notchDisplay
      anchor = nil
    } else if let button = trigger?.button, let win = button.window, let display = win.screen,
      display.frame.contains(win.frame.origin), win.frame.width > 0
    {
      panelDisplay = display
      anchor = win.convertToScreen(button.convert(button.bounds, to: nil))
    } else if let screen {
      panelDisplay = screen
      let x = preview ? screen.frame.maxX - 190 : pointer.x
      anchor = NSMakeRect(
        x, screen.frame.maxY - max(NSStatusBar.system.thickness, screen.safeAreaInsets.top), 1, 1)
    }
    guard panelDisplay != nil else { return }
    if !panelOpen { engine.panelOpened(fromKeyboard: false) }
    engine.refreshItems()
    render()
    if anchor != nil {
      let animate = !shelf.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      shelf.alphaValue = animate ? 0 : 1
      shelf.orderFrontRegardless()
      shelf.makeKey()
      if animate {
        NSAnimationContext.runAnimationGroup { context in
          context.duration = 0.12
          shelf.animator().alphaValue = 1
        }
      }
    }
    lastInside = true
    guardUntil = Date().addingTimeInterval(preview ? 3.0 : 0.25)
    if preview { closeLater() }
  }
  private func hide(immediate: Bool = false) {
    pending?.cancel()
    lastInside = false
    let wasOpen = panelOpen
    notch.dismiss(immediate: immediate)
    if shelf.isVisible { shelf.orderOut(nil) }
    if wasOpen { engine.panelClosed() }
  }
  @objc private func inspect() {
    prefs.tab = 1
    settings()
  }
  private func settings() {
    hide()
    if window == nil {
      let win = NSWindow(
        contentRect: NSMakeRect(0, 0, 604, 608),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered, defer: false)
      win.title = "NotchShelf"
      win.titleVisibility = .hidden
      win.titlebarAppearsTransparent = true
      win.isReleasedWhenClosed = false
      win.delegate = self
      win.contentView = NSHostingView(
        rootView: SettingsView(engine: engine, prefs: prefs).padding(.top, 5))
      win.setContentSize(NSSize(width: 604, height: 610))
      win.center()
      window = win
    }
    engine.refreshItems()
    prefs.syncSpace()
    prefs.dashboardOpen = true
    prefs.updateMonitoring()
    NSApp.activate()
    window?.makeKeyAndOrderFront(nil)
  }
  func windowWillClose(_ notification: Notification) {
    prefs.dashboardOpen = false
    prefs.updateMonitoring()
    engine.cancelAddingAccess()
    window = nil
  }
  func windowDidMiniaturize(_ notification: Notification) {
    prefs.dashboardOpen = false
    prefs.updateMonitoring()
  }
  func windowDidDeminiaturize(_ notification: Notification) {
    prefs.dashboardOpen = true
    prefs.updateMonitoring()
  }
  private func updatePins() {
    for metric in Metric.allCases {
      guard prefs.monitor.pinned.contains(metric) else {
        if let item = pins.removeValue(forKey: metric) { NSStatusBar.system.removeStatusItem(item) }
        continue
      }
      if pins[metric] == nil {
        let item = NSStatusBar.system.statusItem(withLength: MetricBadge.width(metric))
        item.autosaveName = "Metric." + metric.rawValue
        item.button?.target = self
        item.button?.action = #selector(inspect)
        if let button = item.button {
          let badge = MetricBadge(metric)
          badge.setFrameOrigin(
            NSPoint(x: button.bounds.midX - badge.frame.width / 2, y: button.bounds.midY - 11))
          button.addSubview(badge)
        }
        pins[metric] = item
      }
      let v = prefs.monitor.values[metric] ?? Reading()
      let label =
        metric == .network
        ? v.value.replacingOccurrences(of: "  ", with: "\n") : metric.title + "\n" + v.value
      let button = pins[metric]?.button
      if button?.accessibilityLabel() != label {
        (button?.subviews.first { $0 is MetricBadge } as? MetricBadge)?.reading = v
        button?.setAccessibilityLabel(label)
        button?.toolTip = metric.title + " · " + v.value + "  " + v.detail
      }
    }
  }
  private func menu(_ entries: [MenuCopyEntry], _ select: @escaping @MainActor (Int) -> Void)
    -> NSMenu
  {
    let list = NSMenu()
    list.autoenablesItems = false
    for entry in entries {
      if entry.isSeparator {
        list.addItem(.separator())
        continue
      }
      let item = list.addItem(withTitle: entry.title, action: nil, keyEquivalent: "")
      item.isEnabled = entry.isEnabled
      item.state = entry.isChecked ? .on : .off
      if entry.children.isEmpty {
        item.target = self
        item.action = #selector(chosen(_:))
        item.tag = entry.handle
        item.representedObject = select
      } else {
        item.submenu = menu(entry.children, select)
      }
    }
    return list
  }
  @objc private func chosen(_ item: NSMenuItem) {
    let f = item.representedObject as? @MainActor (Int) -> Void
    f?(item.tag)
  }
}

let app = NSApplication.shared
let delegate = Application()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
