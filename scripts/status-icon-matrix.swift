// 矩阵探针：一个 App 里同时挂 6 个项目，每个只差**一个**属性 —— 用来找出
// 「为什么只有 KeepAwake 的图标在非焦点屏上不画，而别的第三方 App 两块屏都有」。
//
// 已经确认的症状（肉眼实测，2026-11-29）：
//   - 焦点在外接屏 → 图标只出现在外接屏那条顶栏，内置屏没有；
//   - 焦点切回内置屏 → 反过来；
//   - magpie / Snipaste / 输入法那些**两块屏都有**。
// 也就是说：我们的项目只挂在**当前焦点屏**上，别人的挂在每块屏上。
//
// 这 6 个变体各自对应一个怀疑点（按从左到右的创建顺序）：
//   1 火焰 flame.fill   不染色（基准）
//   2 水滴 drop.fill    contentTintColor = .systemOrange
//   3 太阳 sun.max.fill 不染色（第二个基准）
//   4 叶子 leaf.fill    contentTintColor = .systemRed
//
// 判读：焦点切到外接屏，看**内置屏**顶栏上这 6 个符号还剩哪几个。
//   - 全都在 → 项目级属性都不是原因，问题在 App 级别（打包/激活策略/启动方式），下一步换 App 级对照；
//   - 某个符号单独不在 → 就是它对应的那个属性，回到 App 里改掉即可。
//
// 用法：sh scripts/status-icon-matrix.sh [秒数]   （默认 240 秒，到时自己撤干净退出）

import AppKit

final class Probe: NSObject, NSApplicationDelegate {
    var items: [NSStatusItem] = []
    var tick = 0

    func say(_ line: String) {
        print(line)
        fflush(stdout)
    }

    /// 位图版的图标：1x / 2x 各一张（和 App 现在的画法一致）
    func bitmapImage(symbol: String, canvas: NSSize) -> NSImage? {
        guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: symbol) else { return nil }
        glyph.isTemplate = true
        let origin = NSPoint(
            x: (canvas.width - glyph.size.width) / 2,
            y: (canvas.height - glyph.size.height) / 2 + 0.5)
        let image = NSImage(size: canvas)
        for scale in [1, 2] {
            let factor = CGFloat(scale)
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(canvas.width * factor), pixelsHigh: Int(canvas.height * factor),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
            rep.size = canvas
            guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            glyph.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        image.isTemplate = true
        return image
    }

    func makeItem(symbol: String, canvas: NSSize = StatusIcon.canvas,
                  square: Bool = false, tint: Bool = false, tintColor: NSColor = .systemOrange,
                  menu: Bool = false, autosave: String? = nil) -> NSStatusItem {
        let length: CGFloat = square ? NSStatusItem.squareLength : NSStatusItem.variableLength
        let item = NSStatusBar.system.statusItem(withLength: length)
        item.button?.image = bitmapImage(symbol: symbol, canvas: canvas)
        item.button?.title = ""
        item.button?.imagePosition = .imageOnly
        item.button?.toolTip = symbol
        if tint { item.button?.contentTintColor = tintColor }
        if menu { item.menu = NSMenu() }
        if let autosave { item.autosaveName = autosave }
        return item
    }

    func applicationDidFinishLaunching(_ n: Notification) {

        items.append(makeItem(symbol: "flame.fill"))
        items.append(makeItem(symbol: "drop.fill", tint: true))
        items.append(makeItem(symbol: "sun.max.fill"))
        items.append(makeItem(symbol: "leaf.fill", tint: true, tintColor: .systemRed))

        say("变体（从左到右，按创建顺序）：")
        say("  火焰 = 不染色 | 水滴 = 橙色染色 | 太阳 = 不染色 | 叶子 = 红色染色")
        say("  判读：焦点切走之后，染色那两个（水滴/叶子）不见、不染色那两个（火焰/太阳）还在 → 是 contentTintColor 的锅")
        say("屏幕数 = \(NSScreen.screens.count)；\(NSScreen.screens.map { $0.localizedName }.joined(separator: " | "))")

        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in self.sample() }
        let seconds = CommandLine.arguments.count > 1 ? (Double(CommandLine.arguments[1]) ?? 240) : 240
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            for item in self.items { NSStatusBar.system.removeStatusItem(item) }
            self.say("--- 结束（6 个项目已撤掉）---")
            exit(0)
        }
    }

    func sample() {
        tick += 1
        // 每 10 拍（约 4 秒）打一行，避免刷屏
        guard tick % 10 == 1 else { return }
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
        let mouse = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.localizedName ?? "?"
        let hosts = items.compactMap { $0.button?.window?.screen?.localizedName }.joined(separator: ",")
        let inks = items.map { item -> String in
            guard let b = item.button, b.frame.width > 0 else { return "-" }
            return String(Int(b.frame.width)) + "x" + String(Int(b.frame.height))
        }
        say("t\(tick) 前台=\(front) 鼠标=\(mouse) 项目所在屏=[\(hosts)] 各项目按钮=\(inks.joined(separator: " "))")
    }
}

let app = NSApplication.shared
let d = Probe()
app.delegate = d
app.setActivationPolicy(.accessory)
app.run()