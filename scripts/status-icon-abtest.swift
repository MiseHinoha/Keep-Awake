// 对照实验：drawingHandler 延迟绘制 vs 预渲染位图 —— 顶栏在「非焦点屏」上画不出谁。
//
// 背景：接第二块屏之后，焦点在外接屏时，内置屏那条顶栏上 KeepAwake 的图标整片消失，
// 但菜单还点得开；同一时刻 magpie / Snipaste / 微信输入法这些第三方项目都还在。
// 它们和这份代码唯一的差别就是图标是预渲染好的位图。
//
// 这个探针同时建两个 status item，两态的画布、位置、符号样式完全一样，只差「图的种类」：
//   A（月亮） = 预渲染位图 —— 现在 App 用的画法
//   B（咖啡杯） = drawingHandler —— 改动之前的画法
//
// 跑法：把焦点在外接屏和内置屏之间来回切，看**非焦点那块屏**的顶栏上：
//   只有 B 不在  → 坐实「空壳图在合成器那边画不出来」
//   两个都不在    → 问题不在图的种类，要看是不是项目本身需要重建（见 README 的排查记录）
//   两个都在      → 这条路径已经不是当前问题
//
// 探针每 0.4 秒还会把两个按钮各自离屏画一遍、数不透明像素（0 = 画不出东西），
// 以及记录各自落在哪块屏上 —— 这些数字要留档，别只看眼睛。
//
// 退出时自己收拾干净：两个项目都撤掉，顶栏不留东西。

import AppKit

final class Probe: NSObject, NSApplicationDelegate {
    var itemA: NSStatusItem!
    var itemB: NSStatusItem!
    var tick = 0

    // MARK: 两种画法（几何完全一致，只有「什么时候真的变成像素」不同）

    /// drawingHandler：交给系统的是一段「画的时候再展开」的代码，图本身没有像素
    func lazyImage(symbol: String, description: String) -> NSImage? {
        guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: description) else { return nil }
        glyph.isTemplate = true
        let canvas = StatusIcon.canvas
        let origin = NSPoint(
            x: (canvas.width - glyph.size.width) / 2,
            y: (canvas.height - glyph.size.height) / 2 + StatusIcon.verticalNudge)
        let image = NSImage(size: canvas, flipped: false) { rect in
            glyph.draw(at: NSPoint(x: rect.minX + origin.x, y: rect.minY + origin.y),
                       from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// 预渲染位图：同样一张画布、同一个位置，但立刻画成 1x / 2x 两张位图
    func bitmapImage(symbol: String, description: String) -> NSImage? {
        guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: description) else { return nil }
        glyph.isTemplate = true
        let canvas = StatusIcon.canvas
        let origin = NSPoint(
            x: (canvas.width - glyph.size.width) / 2,
            y: (canvas.height - glyph.size.height) / 2 + StatusIcon.verticalNudge)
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

    // MARK: 量

    /// 把按钮离屏画进一张位图，数不透明像素：0 就是「画不出东西」的可观测证据
    func inkPixels(_ item: NSStatusItem) -> Int {
        guard let button = item.button, button.frame.width > 0 else { return -1 }
        let w = Int(button.frame.width), h = Int(button.frame.height)
        guard w > 0, h > 0 else { return -1 }
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return -1 }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return -1 }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        button.draw(button.bounds)
        NSGraphicsContext.restoreGraphicsState()

        var count = 0
        guard let data = rep.bitmapData else { return -1 }
        let total = rep.pixelsWide * rep.pixelsHigh * 4
        var i = 3
        while i < total {
            if data[i] > 8 { count += 1 }
            i += 4
        }
        return count
    }

    /// 图里到底有没有像素 —— 这才是「非焦点屏看不见」的根因所在
    func describe(_ image: NSImage?) -> String {
        guard let image else { return "建不出图" }
        let reps = image.representations.map { rep -> String in
            let cls = String(describing: type(of: rep))
            return rep.pixelsWide > 0 ? "\(cls) \(rep.pixelsWide)x\(rep.pixelsHigh)px"
                                      : "\(cls) 无像素"
        }
        let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            .map { "cgImage \($0.width)x\($0.height)px" } ?? "取不到 cgImage"
        return reps.joined(separator: " / ") + "；" + cg
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        let lazy = lazyImage(symbol: "flame.fill", description: "A")
        say("A（火焰，drawingHandler）：" + describe(lazy))
        // B 用「太阳」而不是咖啡杯：App 自己的图标就是咖啡杯，两个杯同屏会分不清谁是谁。
        let bitmap = bitmapImage(symbol: "sun.max.fill", description: "B")
        say("B（太阳，预渲染位图）：" + describe(bitmap))

        itemA = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        itemA.button?.image = lazy
        itemA.button?.title = ""
        itemA.button?.imagePosition = .imageOnly
        itemA.button?.toolTip = "A：drawingHandler"

        itemB = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        itemB.button?.image = bitmap
        itemB.button?.title = ""
        itemB.button?.imagePosition = .imageOnly
        itemB.button?.toolTip = "B：预渲染位图"

        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in self.sample() }
        let seconds = CommandLine.arguments.count > 1 ? (Double(CommandLine.arguments[1]) ?? 30) : 30
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            self.cleanup()
            print("--- 结束（已撤掉两个探针项目）---")
            exit(0)
        }
    }

    func cleanup() {
        for item in [itemA, itemB] {
            if let item { NSStatusBar.system.removeStatusItem(item) }
        }
    }

    /// 立刻把这一行刷出去：stdout 接管道/文件时是块缓冲，不 flush 就只能在退出时一次看到，
    /// 探针跑到一半想看「现在是什么状态」就看不到。
    func say(_ line: String) {
        print(line)
        fflush(stdout)
    }

    func sample() {
        tick += 1
        let a = inkPixels(itemA)
        let b = inkPixels(itemB)
        let mainScreen = NSScreen.main?.localizedName ?? "nil"
        let mouseOn = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.localizedName ?? "?"
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
        let hostA = itemA.button?.window?.screen?.localizedName ?? "nil"
        let hostB = itemB.button?.window?.screen?.localizedName ?? "nil"
        say("t\(tick) A(drawingHandler)=\(a)px B(位图)=\(b)px 屏幕数=\(NSScreen.screens.count) main=\(mainScreen) 前台=\(front) 鼠标=\(mouseOn) Ahost=\(hostA) Bhost=\(hostB)")
    }
}

let app = NSApplication.shared
let d = Probe()
app.delegate = d
app.setActivationPolicy(.accessory)
app.run()
