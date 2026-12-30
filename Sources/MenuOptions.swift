import AppKit
import CapyBarCore
import SwiftUI

/// Only the menu bar visibility preference. No grants, live activity settings
/// or agent processes are changed. Always re-read before updating a single entry.
@MainActor struct IndicatorChoice {
  let store: any AllowListStore
  private func snapshot() -> (Data, TrackedApplications.List)? {
    guard store.access == .granted, case .value(let raw) = store.read(),
      let data = raw as? Data, case .success(let list) = TrackedApplications.decode(data),
      list.issue == nil, !list.raw.isEmpty,
      list.entries.filter({ $0.bundleID == TrackedApplications.indicatorID }).count <= 1
    else { return nil }
    return (data, list)
  }
  var hidden: Bool? {
    guard let (_, list) = snapshot() else { return nil }
    return list.entries.first { $0.bundleID == TrackedApplications.indicatorID }?.isAllowed == false
  }
  func setHidden(_ value: Bool) -> Bool {
    guard let (old, list) = snapshot() else { return false }
    let wasHidden =
      list.entries.first { $0.bundleID == TrackedApplications.indicatorID }?.isAllowed == false
    if wasHidden == value { return true }
    guard let changed = TrackedApplications.settingIndicator(!value, in: list),
      let data = TrackedApplications.encode(changed),
      case .value(let current) = store.read(), current as? Data == old,
      store.write(data)
    else { return false }
    return hidden == value
  }
}

struct IndicatorRow: View {
  let enabled: Bool
  @Binding var hidden: Bool
  var offerMaintenance = false
  @State private var confirm = false
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Toggle(
        "隐藏「系统与 App 保护覆盖」菜单栏图标",
        isOn: Binding(
          get: { hidden },
          set: {
            if $0 { confirm = true } else { hidden = false }
          })
      ).toggleStyle(.switch).disabled(!enabled)
      if offerMaintenance {
        HStack {
          Text("当前仅隐藏一次。").foregroundStyle(.secondary)
          Button("保持隐藏…") { confirm = true }
        }.font(.callout)
      } else {
        Text("只管理普通提示图标。单个应用的实时活动仍由系统设置控制。").font(.callout).foregroundStyle(.secondary)
      }
      Button("管理实时活动…") { _ = AccessibilityTrust.openSettings() }.buttonStyle(.link)
    }.alert("隐藏系统访问提示图标？", isPresented: $confirm) {
      Button("取消", role: .cancel) {}
      Button("保持隐藏") { hidden = true }
    } message: {
      Text("会隐藏所有应用的白色控制提示，并在系统重建图标时自动恢复隐藏。退出后设置可能保留。你可能无法及时察觉其他应用正在控制 Mac。权限保持不变，关闭此开关可恢复显示。")
    }
  }
}

struct RestartApp: Identifiable {
  let id: String
  let name: String
  let url: URL
  let pid: pid_t
  static func eligible(_ id: String, _ url: URL, own: String?) -> Bool {
    let path = url.standardizedFileURL.path
    return !id.isEmpty && id != own && !id.hasPrefix("com.apple.") && url.isFileURL
      && url.pathExtension == "app" && !path.hasPrefix("/System/") && !path.contains("/Contents/")
      && !path.contains("/AppTranslocation/")
  }
  @MainActor static func candidates(_ ids: [String]) -> [Self] {
    Set(ids).compactMap { id -> Self? in
      let instances = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter {
        !$0.isTerminated
      }
      guard instances.count == 1, let app = instances.first, app.activationPolicy != .prohibited,
        app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
        let url = app.bundleURL, eligible(id, url, own: Bundle.main.bundleIdentifier)
      else { return nil }
      return Self(id: id, name: app.localizedName ?? id, url: url, pid: app.processIdentifier)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
  @MainActor func restart() async -> String? {
    guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
      app.bundleIdentifier == id, app.bundleURL == url, Bundle(url: url)?.bundleIdentifier == id,
      FileManager.default.isExecutableFile(atPath: app.executableURL?.path ?? ""),
      app.terminate()
    else { return name + " 未退出" }
    for _ in 0..<60 {
      if app.isTerminated { break }
      try? await Task.sleep(for: .milliseconds(200))
    }
    guard app.isTerminated else { return name + " 仍在运行，请手动重开" }
    if NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
      !$0.isTerminated
    }) {
      return nil
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    do {
      _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
      return nil
    } catch { return name + " 未能重开" }
  }
}

@MainActor @Observable final class RestartPlan {
  var apps: [RestartApp] = []
  var selection: Set<String> = []
  var showing = false
  var running = false
  var status: String?
  func prepare(_ ids: [String]) {
    guard !running else { return }
    apps = RestartApp.candidates(ids)
    selection = []
    showing = true
  }
  var targets: [RestartApp] { apps.filter { selection.contains($0.id) } }

  func run(done: @escaping @MainActor () -> Void) {
    guard showing, !running else { return }
    let targets = self.targets
    showing = false
    running = true
    status = "正在重启菜单栏…"
    Task {
      defer {
        running = false
        done()
      }
      guard let old = MenuBarAgentWatch.restart() else {
        status = "菜单栏未能重启，未退出其他应用。"
        return
      }
      var ready = false
      for _ in 0..<40 {
        try? await Task.sleep(for: .milliseconds(200))
        if let current = MenuBarAgentWatch.currentPID(), current != old {
          ready = true
          break
        }
      }
      guard ready else {
        status = "未确认菜单栏恢复，已跳过应用重启。"
        return
      }
      var errors: [String] = []
      for app in targets {
        status = "正在重开 " + app.name + "…"
        if let message = await app.restart() { errors.append(message) }
      }
      if targets.isEmpty {
        status = "菜单栏已重启。"
      } else {
        status = errors.isEmpty ? "菜单栏已重启，已重开 \(targets.count) 个应用。" : errors.joined(separator: "、")
      }
    }
  }
}

struct RestartSheet: View {
  @Bindable var plan: RestartPlan
  let done: @MainActor () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("让新间距生效").font(.title2.bold())
      Text("菜单栏会短暂消失。可同时重开下列应用，请先保存工作。网络连接、同步或远程会话可能中断。").fixedSize(
        horizontal: false, vertical: true)
      HStack {
        Text("可重启的菜单栏应用").font(.headline)
        Spacer()
        Button(plan.selection.count == plan.apps.count ? "取消全选" : "全选") {
          plan.selection = plan.selection.count == plan.apps.count ? [] : Set(plan.apps.map(\.id))
        }.buttonStyle(.link).disabled(plan.apps.isEmpty)
      }
      if plan.apps.isEmpty { Text("未检测到可重开的应用。").foregroundStyle(.secondary) }
      ScrollView {
        VStack(alignment: .leading, spacing: 9) {
          ForEach(plan.apps) { app in
            Toggle(
              isOn: Binding(
                get: { plan.selection.contains(app.id) },
                set: { on in
                  if on { plan.selection.insert(app.id) } else { plan.selection.remove(app.id) }
                })
            ) {
              HStack {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(
                  width: 22, height: 22)
                Text(app.name)
              }
            }.toggleStyle(.checkbox).help(app.url.path)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: min(210, CGFloat(plan.apps.count) * 32))
      Text("仅请求正常退出。系统应用、内嵌助手和 NotchShelf 请按需另行重开。").font(.caption).foregroundStyle(.secondary)
      Divider()
      HStack {
        Spacer()
        Button("稍后") { plan.showing = false }.keyboardShortcut(.cancelAction)
        Button(plan.selection.isEmpty ? "仅重启菜单栏" : "重启菜单栏和 \(plan.selection.count) 个应用") {
          plan.run(done: done)
        }.buttonStyle(.borderedProminent)
      }
    }.padding(24).frame(width: 430)
  }
}

struct RefreshRow: View {
  @Binding var rate: RefreshRate
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text("刷新间隔").font(.headline)
        Spacer()
        Picker("刷新间隔", selection: $rate) {
          ForEach(RefreshRate.allCases, id: \.self) { value in
            Text(value.title).tag(value)
          }
        }.labelsHidden().pickerStyle(.segmented).frame(width: 254)
      }
      Text(
        rate.rawValue < 500 ? "高频刷新会增加耗电，适合短时观察。磁盘每 30 秒采样。" : "适用于菜单栏和监控页。磁盘每 30 秒采样。"
      )
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}
