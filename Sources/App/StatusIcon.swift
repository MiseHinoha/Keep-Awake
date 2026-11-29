// 顶栏图标怎么画 —— 单独成文件，是为了让排查工具（scripts/status-icon-probe.swift）
// 能跟 App 编译同一份代码来量位置，而不是各写一遍。
//
// 为什么不是「一行 SF Symbol 名」就完事：
// SF Symbol 给出来的是一张「按字体度量对齐」的图，两个符号各给一张不同宽高的
// （实测：cup.and.saucer.fill 是 20x15、moon.zzz 是 15x17）。而顶栏按钮的宽和高
// 都是按这张图算出来的 —— 于是两个状态的图标尺寸不一样（按钮 36x28 / 32x30）、
// 位置也各偏一点（偏高 1.0 / 2.0 点），切换时肉眼能看到图标上下错、左右跳。
// 统一画进同一张固定画布、居中放：两态尺寸一致（都量到 36x28 的项目、墨迹中心偏差
// 0.2 点 = 0.4 个物理像素），切换时图标不再上下错、左右跳。
//
// 为什么是「预渲染位图」而不是 drawingHandler 延迟绘制：
// 接第二块屏之后，焦点在别的屏上时，非焦点屏的那条顶栏画不出这个图标 ——
// 菜单还点得开（项目在、位置在），只是那一条上没有像素。同一时刻 magpie / Snipaste /
// 输入法那些第三方项目都还在，它们和这份代码唯一的差别就是图标是预渲染好的位图。
// 现代 macOS 的顶栏由 MenuBarAgent 合成分发到每块屏，交给它的必须是**有像素的图**：
// drawingHandler 那张图在合成器那边是空壳（探针实测：取 cgImage 之后表示仍是
// NSCustomImageRep、Pixels=0x0），非焦点屏拿不到像素就画不出来。
// 所以这里一次把两种倍率都画出来（1x 给外接屏、2x 给 Retina），
// 既能被合成器直接画，又保持矢量符号在 Retina 上的清晰度。

import AppKit

enum StatusIcon {
    /// 两态共用的画布尺寸：宽 20 = 最宽的那个符号（咖啡杯）的自然宽度，
    /// 高 28 = 原来「用 SF Symbol 原图」时那个项目的按钮高度（杯子那版 36x28）。
    /// 为什么高度要特意对上按钮：普通图片做按钮时，**按钮高度 = 图片高度**（实测 24 以下是 22 的下限），
    /// 而按钮会决定点得中的范围和悬停高亮的大小 —— 取 28 就跟改动前一样，
    /// 不会让顶栏项目比以前矮一截。图片是透明的，画布高一点不会让图标变大。
    static let canvas = NSSize(width: 20, height: 28)

    /// 画布内整体上移多少点（正 = 往上；AppKit 坐标原点在左下）。
    /// 数字是量出来的，不是猜的：跑 `sh scripts/status-icon-probe.sh`，它会把墨迹中心
    /// 跟顶栏项目窗口的正中对比，目标是偏差 0 点。实测：0 和 +0.5 都只差 0.2 点
    /// （0.4 个物理像素，量不出区别），取 +0.5 是因为那样符号画在整点上 ——
    /// 万一接的是 1x 显示器，整点落位不会糊。
    static let verticalNudge: CGFloat = 0.5

    /// 预渲染哪些倍率。1x 给非 Retina 外接屏（否则 2x 图被降采样会发灰），
    /// 2x 给内置 Retina 屏和多数外接屏。AppKit 按落点屏的 backingScaleFactor 自己挑。
    private static let scales: [Int] = [1, 2]

    /// 画一枚图标。
    ///
    /// `color` 有值 = 这个状态要自己的颜色（开 = 橙色）。**颜色必须画进图里，不能用
    /// `button.contentTintColor` 去染**：macOS 27 上给顶栏按钮设 contentTintColor 之后，
    /// 这个项目在**非焦点屏**的顶栏上整片画不出来（实测：同样四个项目，染色的两个消失、
    /// 不染色的两个都在；换颜色也照样消失）。所以这里用符号的调色板配置把颜色烘进图，
    /// 图像就不是 template 了，AppKit 不再二次染色 —— 也就不走那条会掉像素的路径。
    /// `color` 为空 = 用 template，跟着菜单栏的明暗自己反色（关 = 月亮就是这么来的）。
    static func make(symbol: String, description: String, color: NSColor? = nil) -> NSImage? {
        guard var glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: description) else {
            return nil
        }
        if let color {
            glyph = glyph.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color])) ?? glyph
            glyph.isTemplate = false
        } else {
            glyph.isTemplate = true
        }
        // 不四舍五入到整点：画布高与符号高奇偶不同，精确的居中是 .5 点——
        // 在 2x 屏上 .5 点正好落在一个像素上（清晰），而取整反而会引入 0.5 点的偏心。
        let origin = NSPoint(
            x: (canvas.width - glyph.size.width) / 2,
            y: (canvas.height - glyph.size.height) / 2 + verticalNudge)

        let image = NSImage(size: canvas)
        for scale in scales {
            guard let rep = bitmap(glyph, origin: origin, scale: scale) else { return nil }
            image.addRepresentation(rep)
        }
        image.isTemplate = (color == nil)
        return image
    }

    /// 把符号按给定倍率真的画进一张位图：`rep.size` 设成逻辑点尺寸后，
    /// 绘制就会自动按 pixels/points 的比例放大 —— 画的是同一套坐标，不吃第二份布局代码。
    private static func bitmap(_ glyph: NSImage, origin: NSPoint, scale: Int) -> NSBitmapImageRep? {
        let factor = CGFloat(scale)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(canvas.width * factor),
            pixelsHigh: Int(canvas.height * factor),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0) else { return nil }
        rep.size = canvas
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        glyph.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
}
