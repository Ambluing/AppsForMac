import SwiftUI
import Combine

@main
@MainActor
enum GPTQuotaBar {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let quota = QuotaStore()
    private let popover = NSPopover()
    private var item: NSStatusItem?
    private var subscription: AnyCancellable?
    private var outsideClickMonitors: [Any] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.item = item
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: QuotaPanel(store: quota))
        subscription = quota.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateIcon() }
        }
        updateIcon()
        quota.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopWatchingOutsideClicks()
        quota.stop()
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = item?.button {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            watchOutsideClicks()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        stopWatchingOutsideClicks()
    }

    private func watchOutsideClicks() {
        guard popover.isShown, outsideClickMonitors.isEmpty else { return }
        let mouseDown: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mouseDown, handler: { [weak self] _ in
            DispatchQueue.main.async { self?.popover.performClose(nil) }
        }) {
            outsideClickMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: mouseDown, handler: { [weak self] event in
            guard let self, self.popover.isShown else { return event }
            if let panelWindow = self.popover.contentViewController?.view.window, event.window === panelWindow {
                return event
            }
            if let button = self.item?.button, let buttonWindow = button.window,
               event.window === buttonWindow,
               button.bounds.contains(button.convert(event.locationInWindow, from: nil)) {
                return event
            }
            self.popover.performClose(nil)
            return event
        }) {
            outsideClickMonitors.append(monitor)
        }
    }

    private func stopWatchingOutsideClicks() {
        outsideClickMonitors.forEach { NSEvent.removeMonitor($0) }
        outsideClickMonitors.removeAll()
    }

    private func updateIcon() {
        guard let button = item?.button else { return }
        let week = quota.meter(.week)
        let fiveHours = quota.meter(.fiveHours)
        let description = (["Codex 额度"] + [week, fiveHours].map { meter in
            guard let window = meter.window else { return "\(meter.period.title) 暂无数据" }
            let remaining = quotaPercent(1 - window.fraction)
            guard !meter.isStale else { return "\(meter.period.title) 上次剩余 \(remaining)（旧读数）" }
            let day = meter.currentDay.map { "第 \($0) 天，" } ?? ""
            let expected = meter.expectedUsedFraction.map { "，当前预期已用 " + quotaPercent($0) } ?? ""
            return "\(meter.period.title) \(day)剩余 \(remaining)" + expected
        }).joined(separator: "，")
        let dark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let image = QuotaGlyph(week: week, fiveHours: fiveHours, dark: dark).image()
        image.isTemplate = false
        image.accessibilityDescription = description
        button.image = image
        button.title = ""
        button.toolTip = description
        button.setAccessibilityLabel(description)
    }
}

private struct QuotaGlyph {
    let week: QuotaMeter
    let fiveHours: QuotaMeter

    let dark: Bool
    private var ink: NSColor { dark ? .white : NSColor(white: 0.12, alpha: 1) }

    func image() -> NSImage {
        NSImage(size: NSSize(width: 22, height: 22), flipped: false) { _ in
            let today = week.currentDay
            for day in 1...7 {
                let current = today == day
                let x = 2 + CGFloat(day - 1) * 3
                let mark = NSRect(x: x - 1, y: current ? 14 : 15.5,
                                  width: 2, height: current ? 5 : 2)
                ink.withAlphaComponent(current ? 1 : 0.68).setFill()
                NSBezierPath(roundedRect: mark, xRadius: 0.75, yRadius: 0.75).fill()
            }
            drawRemaining(week, y: 9)
            drawRemaining(fiveHours, y: 4)
            return true
        }
    }

    private func drawRemaining(_ meter: QuotaMeter, y: CGFloat) {
        let rect = NSRect(x: 1, y: y, width: 20, height: 3)
        let track = NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5)
        guard let window = meter.window, !meter.isStale else {
            ink.withAlphaComponent(0.55).setFill()
            NSBezierPath(ovalIn: NSRect(x: 9.5, y: y, width: 3, height: 3)).fill()
            return
        }
        ink.withAlphaComponent(0.23).setFill()
        track.fill()
        guard window.fraction < 1 else { return }
        let width = max(1, rect.width * (1 - window.fraction))
        NSGraphicsContext.saveGraphicsState()
        track.addClip()
        (dark ? meter.intensityColor : meter.intensityTextColor).setFill()
        NSBezierPath(rect: NSRect(x: rect.minX, y: y, width: width, height: rect.height)).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}

private func quotaPercent(_ fraction: Double) -> String {
    fraction.formatted(.percent.precision(.fractionLength(0...2)))
}

private struct QuotaPanel: View {
    @ObservedObject var store: QuotaStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Codex 额度").font(.system(size: 16, weight: .semibold))
                Spacer()
                if store.status == nil {
                    Text("每 3 秒刷新")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 4)
            quotaRow(store.meter(.week), barLabel: "上方横条")
            Divider()
            quotaRow(store.meter(.fiveHours), barLabel: "下方横条")
            Divider()
            if let status = store.status {
                Label(status, systemImage: "info.circle")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            HStack {
                if let sample = store.sample {
                    Text("上次读取 \(sample.receivedAt.formatted(date: .omitted, time: .standard))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("退出") { NSApplication.shared.terminate(nil) }
                    .controlSize(.small)
                    .keyboardShortcut("q")
            }
            .padding(.top, 10)
        }
        .padding(16)
        .frame(width: 328)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func quotaRow(_ meter: QuotaMeter, barLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(meter.period.title).font(.system(size: 13, weight: .semibold))
                if let day = meter.currentDay {
                    Text("第 \(day) / 7 天")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if let window = meter.window {
                    Text(meter.isStale ? "上次剩余" : "剩余")
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: meter.intensityTextColor))
                    Text(quotaPercent(1 - window.fraction))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(nsColor: meter.intensityTextColor))
                } else {
                    Text(store.sample == nil ? "暂无数据" : "服务未返回此窗口")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            QuotaTrack(meter: meter)
            if let window = meter.window {
                HStack {
                    metric(meter.isStale ? "上次已用" : "实际已用", value: quotaPercent(window.fraction))
                    Spacer(minLength: 12)
                    metric("当前预期", value: meter.expectedUsedFraction.map(quotaPercent) ?? "—",
                           hasMarker: true)
                }
                HStack(spacing: 6) {
                    Text(barLabel)
                    Text("·").accessibilityHidden(true)
                    if let reset = window.resetDate, reset > meter.now {
                        Text("\(reset.formatted(date: .abbreviated, time: .shortened)) 重置")
                    } else if window.resetDate != nil {
                        Text("等待新周期读数")
                    } else {
                        Text("重置时间未知")
                    }
                    Spacer()
                    if meter.isStale {
                        Text("旧读数")
                    } else if let pace = meter.pace {
                        Text(pace.label(for: meter.period))
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 12)
    }

    private func metric(_ label: String, value: String, hasMarker: Bool = false) -> some View {
        HStack(spacing: 4) {
            if hasMarker {
                Capsule().fill(Color.black).frame(width: 2, height: 9).accessibilityHidden(true)
            }
            Text(label).foregroundStyle(.secondary)
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(.caption)
    }
}

private struct QuotaTrack: View {
    let meter: QuotaMeter

    var body: some View {
        GeometryReader { geometry in
            let spacing = 3.0
            let count = meter.period.segments
            let trackWidth = geometry.size.width - spacing * Double(count - 1)
            ZStack(alignment: .leading) {
                HStack(spacing: spacing) {
                    ForEach(0..<count, id: \.self) { index in
                        let width = trackWidth * meter.period.share(for: index)
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.primary.opacity(0.10))
                            Rectangle().fill(Color(nsColor: meter.segmentColor(for: index)))
                                .frame(width: width * meter.fillFraction(for: index))
                        }
                        .frame(width: width, height: 6)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                }
                if let expected = meter.expectedUsedFraction {
                    let completed = (1..<count).filter { meter.period.budgetBefore($0) <= expected }.count
                    let marker = trackWidth * expected + spacing * Double(completed)
                    Capsule()
                        .fill(Color.black)
                        .frame(width: 2, height: 12)
                        .overlay {
                            Capsule().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1)
                                .padding(-0.5)
                        }
                        .offset(x: min(geometry.size.width - 2, max(0, marker - 1)))
                }
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }

}
