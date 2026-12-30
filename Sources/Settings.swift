import CapyBarCore
import ServiceManagement
import SwiftUI

@MainActor @Observable final class Prefs {
  var button = UserDefaults.standard.bool(forKey: "button") {
    didSet {
      UserDefaults.standard.set(button, forKey: "button")
      changed?()
    }
  }
  var hasNotch = false
  var dashboardOpen = false
  var tab = 0 { didSet { updateMonitoring() } }
  var login = LoginItem.status
  var loginError: String?
  var spacing = Spacing.current()
  var undo: Spacing?
  var notice: String?
  let restart = RestartPlan()
  var savedSpacing = false
  var previewValue = Double(Spacing.current().space ?? 16)
  var conflict = false
  let monitor = Monitor()
  @ObservationIgnored var changed: (() -> Void)?
  @ObservationIgnored var preview: (() -> Void)?
  func updateMonitoring() { monitor.dashboard = dashboardOpen && tab == 1 }
  func syncSpace() {
    let actual = Spacing.current()
    if actual != spacing {
      undo = nil
      spacing = actual
      previewValue = Double(actual.space ?? 16)
    }
  }
  func setSpace(_ target: Spacing, reverting: Bool = false) {
    guard !restart.running else { return }
    restart.status = nil
    let before = Spacing.current()
    guard before == spacing else {
      syncSpace()
      notice = "间距已被其他应用修改，已重新读取。"
      return
    }
    if target.commit() {
      undo = reverting ? nil : before
      savedSpacing = true
      notice = "已保存，可立即重启或等应用下次打开。"
    } else {
      notice = before.commit() ? "保存失败，已回退。" : "未能确认间距，请检查系统设置。"
    }
    spacing = Spacing.current()
    previewValue = Double(spacing.space ?? 16)
  }
}

struct Box<Content: View>: View {
  @ViewBuilder var content: () -> Content
  var body: some View {
    VStack(alignment: .leading, spacing: 12, content: content)
      .padding(16).frame(maxWidth: .infinity, alignment: .leading)
      .background(.background.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.08)))
  }
}

struct Intro: View {
  let name: String
  let caption: String
  let symbol: String
  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: symbol).font(.system(size: 19, weight: .medium)).frame(
        width: 38, height: 38
      )
      .foregroundStyle(.teal).background(
        .teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
      VStack(alignment: .leading, spacing: 4) {
        Text(name).font(.headline)
        Text(caption).font(.callout).foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true)
      }
    }
  }
}

struct SettingsView: View {
  let engine: CubbyController
  @Bindable var prefs: Prefs
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36)
        Text("NotchShelf").font(.system(size: 18, weight: .semibold))
        Spacer()
        Picker("页面", selection: $prefs.tab) {
          Text("图标").tag(0)
          Text("监控").tag(1)
          Text("通用").tag(2)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 230)
      }.padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 14)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          if prefs.tab == 0 {
            IconsPage(engine: engine, prefs: prefs)
          } else if prefs.tab == 1 {
            StatsPage(monitor: prefs.monitor)
          } else {
            GeneralPage(engine: engine, prefs: prefs)
          }
        }.padding(22)
      }.id(prefs.tab)
      Divider()
      HStack {
        Circle().fill(
          engine.isReady && engine.canHide && !engine.isPaused && !prefs.conflict
            ? Color.green : Color.orange
        ).frame(width: 7, height: 7)
        Text(
          engine.isPaused || prefs.conflict
            ? "折叠已暂停"
            : engine.isReady && engine.canHide ? "已折叠 \(engine.hidden.count) 个应用" : "图标管理待设置"
        )
        .foregroundStyle(.secondary)
        Spacer()
        if engine.isReady && !engine.hidden.isEmpty {
          Button(engine.isPaused ? "恢复折叠" : "暂停折叠") { engine.isPaused.toggle() }
        }
        Button("退出") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(.secondary)
          .padding(.leading, 8)
      }.font(.callout).padding(.horizontal, 24).padding(.vertical, 13)
    }.frame(minWidth: 564, idealWidth: 620, minHeight: 490, idealHeight: 665)
  }
}

struct IconsPage: View {
  @Bindable var engine: CubbyController
  @Bindable var prefs: Prefs
  @State private var dragged: String?
  var body: some View {
    Box {
      HStack {
        Text("折叠入口").font(.headline)
        Spacer()
        Picker("折叠入口", selection: $prefs.button) {
          Text("刘海悬停").tag(false)
          Text("菜单栏按钮").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 208)
        Button("预览") { prefs.preview?() }
      }
      Text(
        prefs.button
          ? "点菜单栏的折叠按钮展开，右键打开设置。" : prefs.hasNotch ? "靠近刘海时轻微提示，移入刘海并稍停后展开。" : "目前未检测到刘海，暂用菜单栏按钮。"
      )
      .font(.callout).foregroundStyle(.secondary)
      Divider()
      HStack {
        Text("图标间距").font(.headline)
        Spacer()
        HStack(spacing: max(2, prefs.previewValue)) {
          ForEach(["bolt.fill", "wifi", "speaker.wave.2.fill", "battery.75"], id: \.self) {
            Image(systemName: $0)
          }
        }.font(.system(size: 13)).foregroundStyle(.secondary)
      }
      HStack {
        Slider(value: $prefs.previewValue, in: 2...24, step: 1).accessibilityLabel("间距")
        Text("\(Int(prefs.previewValue)) pt").monospacedDigit().frame(width: 46)
        if let undo = prefs.undo { Button("撤销") { prefs.setSpace(undo, reverting: true) } }
        Button("默认") { prefs.setSpace(Spacing()) }.disabled(prefs.spacing == Spacing())
        Button("应用") {
          let v = Int(prefs.previewValue)
          prefs.setSpace(Spacing(space: v, padding: v))
        }.disabled(Int(prefs.previewValue) == (prefs.spacing.space ?? 16)).buttonStyle(
          .borderedProminent)
      }
      .disabled(prefs.restart.running)
      HStack {
        Text(prefs.restart.status ?? prefs.notice ?? "调整系统菜单栏间距，应用重开后生效。").font(.caption)
          .foregroundStyle(.secondary)
        Spacer()
        if prefs.savedSpacing {
          Button("重启菜单栏…") {
            prefs.restart.prepare(engine.appEntries.filter(\.isRunning).map(\.bundleID))
          }.disabled(prefs.restart.running || engine.isScanning)
        }
      }.sheet(
        isPresented: Binding(get: { prefs.restart.showing }, set: { prefs.restart.showing = $0 })
      ) {
        RestartSheet(plan: prefs.restart) { engine.refreshItems() }
      }
    }
    if prefs.conflict {
      Label("检测到 Thaw 正在运行，请先退出它再启用折叠。", systemImage: "exclamationmark.triangle").foregroundStyle(
        .orange)
    }
    if !engine.isReady || !engine.canHide {
      AccessBox(engine: engine)
    } else {
      Box {
        HStack {
          Text("折叠应用").font(.headline)
          Spacer()
          Button {
            engine.refreshItems()
          } label: {
            Image(systemName: "arrow.clockwise")
          }.help("刷新应用列表")
        }
        Text("拖动应用调整面板顺序。系统顶栏请按住 ⌘ 拖动图标。").font(.callout).foregroundStyle(.secondary)
        if engine.menuBarProblem != nil {
          Label("部分图标未按预期更新。请在「通用」中打开系统菜单栏设置并检查。", systemImage: "exclamationmark.circle")
            .foregroundStyle(.orange)
        }
        if let problem = engine.hidingProblem ?? engine.notes.report?.text {
          Text(problem).foregroundStyle(.orange).font(.callout)
        }
        if engine.appEntries.isEmpty {
          Text(engine.isScanning ? "正在查找菜单栏图标…" : "未发现可折叠的第三方图标").foregroundStyle(.secondary)
        }
        ForEach(Array(engine.appEntries.enumerated()), id: \.element.bundleID) { i, entry in
          Divider()
          HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
            Image(nsImage: entry.icon ?? NSApp.applicationIconImage).resizable().frame(
              width: 23, height: 23)
            Text(entry.name).lineLimit(1)
            Spacer()
            Button {
              engine.moveApps(from: IndexSet(integer: i), to: i - 1)
            } label: {
              Image(systemName: "chevron.up")
            }.disabled(i == 0).help("上移")
            Button {
              engine.moveApps(from: IndexSet(integer: i), to: i + 2)
            } label: {
              Image(systemName: "chevron.down")
            }.disabled(i + 1 == engine.appEntries.count).help("下移")
            Toggle(
              "折叠",
              isOn: Binding(
                get: { engine.hidden.contains(entry.bundleID) },
                set: { engine.setHidden($0, for: entry.bundleID) })
            )
            .toggleStyle(.switch).labelsHidden().accessibilityLabel("折叠 \(entry.name)").disabled(
              engine.isPaused || prefs.conflict)
          }.buttonStyle(.plain).contentShape(Rectangle())
            .onDrag {
              dragged = entry.bundleID
              return NSItemProvider(object: entry.bundleID as NSString)
            }
            .onDrop(of: ["public.utf8-plain-text"], isTargeted: nil) { _ in
              guard let from = engine.appEntries.firstIndex(where: { $0.bundleID == dragged })
              else { return false }
              engine.moveApps(from: IndexSet(integer: from), to: from < i ? i + 1 : i)
              dragged = nil
              return true
            }
        }
      }
    }
  }
}

struct AccessBox: View {
  let engine: CubbyController
  var body: some View {
    Box {
      if let problem = engine.installMessage {
        Text(problem)
      } else {
        Intro(name: "启用图标管理", caption: "仅折叠和打开其他应用的图标需要授权。系统监控可以直接使用。", symbol: "lock.open")
        Divider()
        HStack {
          Label("控制菜单栏图标", systemImage: engine.isTrusted ? "checkmark.circle.fill" : "1.circle")
          Spacer()
          if !engine.isTrusted {
            Button("打开系统设置") { engine.askForAccessibility() }.buttonStyle(.borderedProminent)
          } else {
            Text("已允许").foregroundStyle(.green)
          }
        }
        if !engine.isTrusted {
          Text("在打开的权限列表下点 ＋，添加 NotchShelf 并选择所有 App。返回后会自动检查。").font(.callout).foregroundStyle(
            .secondary
          ).fixedSize(horizontal: false, vertical: true)
        }
        HStack {
          Label("访问菜单栏应用列表", systemImage: "2.circle")
          Spacer()
          Button("选择列表文件") { engine.chooseListFile() }.disabled(
            !engine.isTrusted || engine.isChoosingListFile)
        }
        if engine.isTrusted {
          Text("只需选中 group.com.apple.controlcenter.plist，用于折叠和还原图标。").font(.callout)
            .foregroundStyle(.secondary)
        }
        if case .unsupported = engine.setupStep { Text("列表格式不兼容，已停止写入。").foregroundStyle(.orange) }
        if engine.listChoiceFailed { Text("未能读取列表，请重新选择。").foregroundStyle(.orange) }
      }
    }
  }
}

struct StatsPage: View {
  @Bindable var monitor: Monitor
  let colors: [Metric: Color] = [.cpu: .teal, .ram: .indigo, .disk: .orange, .network: .blue]
  var body: some View {
    RefreshRow(rate: $monitor.refreshRate)
    ForEach(Metric.allCases) { key in
      let sample = monitor.values[key] ?? Reading()
      let color = colors[key] ?? .teal
      Box {
        HStack(spacing: 14) {
          Image(systemName: key.icon).font(.title2).foregroundStyle(color).frame(
            width: 40, height: 40
          ).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
          VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
              Text(key.title).fontWeight(.medium)
              Text(sample.value).monospacedDigit().bold()
            }
            Text(sample.detail).font(.callout).foregroundStyle(.secondary)
          }.frame(minWidth: 148, alignment: .leading)
          Spacer()
          Sparkline(data: monitor.series[key] ?? [], color: color, network: key == .network).frame(
            width: 110, height: 34)
          Spacer()
          Toggle(
            "常驻",
            isOn: Binding(
              get: { monitor.pinned.contains(key) },
              set: { on in
                if on { monitor.pinned.insert(key) } else { monitor.pinned.remove(key) }
              })
          ).toggleStyle(.switch)
        }
      }
    }
    Text("内存为估算占用，磁盘显示启动卷，网络汇总活跃的物理接口。").font(.callout).foregroundStyle(.secondary)
  }
}
struct Sparkline: View {
  let data: [Double]
  let color: Color
  let network: Bool
  var body: some View {
    Canvas { context, size in
      let peak = network ? max(1, data.max() ?? 1) : 1
      let points = Array(data.suffix(40))
      var path = Path()
      for (i, n) in points.enumerated() {
        let p = CGPoint(
          x: Double(i + 40 - points.count) * size.width / 39,
          y: (1 - n / peak) * (size.height - 4) + 2)
        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
      }
      context.stroke(path, with: .color(color), lineWidth: 1.8)
      path.addLine(to: CGPoint(x: size.width, y: size.height))
      path.addLine(to: CGPoint(x: Double(40 - points.count) * size.width / 39, y: size.height))
      path.closeSubpath()
      context.fill(path, with: .color(color.opacity(0.13)))
    }
  }
}
private enum BuildInfo {
  static let label: String = {
    let info = Bundle.main.infoDictionary ?? [:]
    guard let version = info["CFBundleShortVersionString"] as? String,
      let suffix = info["NotchShelfPrerelease"] as? String,
      let build = info["CFBundleVersion"] as? String
    else { return "开发版" }
    return "开发版 \(version)-\(suffix)（构建 \(build)）"
  }()
}

struct GeneralPage: View {
  @Bindable var engine: CubbyController
  @Bindable var prefs: Prefs
  @State private var confirm = false
  private var indicator: IndicatorKeeper { engine.indicator }
  var body: some View {
    Box {
      Toggle(
        "登录时启动",
        isOn: Binding(
          get: { prefs.login == .enabled || prefs.login == .requiresApproval },
          set: { on in
            prefs.loginError = LoginItem.set(on)
            prefs.login = LoginItem.status
          })
      ).toggleStyle(.switch)
      if prefs.login == .requiresApproval { Button("在系统设置中批准") { LoginItem.openSystemSettings() } }
      if let err = prefs.loginError { Text(err).foregroundStyle(.orange) }
      Text("登录后优先恢复图标，再加载监控。不同应用的启动顺序由 macOS 决定。").font(.callout).foregroundStyle(.secondary)
      Divider()
      Toggle("自动折叠新出现的应用", isOn: $engine.hideNewApps).toggleStyle(.switch)
      Text("只影响首次出现的第三方应用，不改变已有分组。").font(.callout).foregroundStyle(.secondary)
    }
    if #available(macOS 27.3, *) {
      Box {
        IndicatorRow(
          enabled: indicator.displayed
            || (indicator.listedHidden != nil && engine.canHide && engine.isReady
              && !engine.isPaused && !prefs.conflict),
          hidden: Binding(get: { indicator.displayed }, set: { indicator.select($0) }),
          offerMaintenance: !indicator.wanted && indicator.listedHidden == true && engine.isReady
            && !engine.isPaused && !prefs.conflict && engine.canHide)
        if let warning = indicator.warning {
          Text(warning).font(.caption).foregroundStyle(.orange)
        } else if indicator.listedHidden == nil {
          Text("请检查菜单栏列表授权。").font(.caption).foregroundStyle(.orange)
        } else if indicator.wanted && (!engine.isReady || engine.isPaused || prefs.conflict) {
          Text("图标管理暂停，暂不自动恢复隐藏。").font(.caption).foregroundStyle(.secondary)
        }
      }.onAppear { indicator.refresh() }
        .onChange(of: engine.isReady) { indicator.refresh() }
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in indicator.refresh() }
    }
    if !engine.isReady || !engine.canHide { AccessBox(engine: engine) }
    Box {
      HStack {
        Text("图标恢复").font(.headline)
        Spacer()
        Button("全部移回菜单栏") { confirm = true }.disabled(engine.hidden.isEmpty || !engine.isReady)
      }
      Text("正常退出时会还原图标并保留分组。按住 Option 启动可暂停折叠。").font(.callout).foregroundStyle(.secondary)
      Button("打开系统菜单栏设置") { engine.openMenuBarSettings() }
    }.confirmationDialog("清空折叠分组并将所有图标移回菜单栏？", isPresented: $confirm) {
      Button("全部移回") { for id in Array(engine.hidden) { engine.setHidden(false, for: id) } }
    }
    Text("NotchShelf  \(BuildInfo.label)   ·   CapyBar (MIT)").font(.caption).foregroundStyle(
      .secondary)
  }
}
