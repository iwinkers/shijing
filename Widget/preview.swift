import SwiftUI
import AppKit
import WidgetKit

// 离屏渲染小组件两种尺寸，输出 PNG 供人工核对排版：
// swiftc -D PREVIEW Sources/WidgetShared.swift Widget/ShijingWidget.swift Widget/preview.swift -o build/widgetpreview
// 注意：ShijingWidget.swift 的 @main 需要用 PREVIEW 条件排除

let repoData = URL(fileURLWithPath: CommandLine.arguments.count > 1
                   ? CommandLine.arguments[1] : "data/sport.json")
let snap = (try? Data(contentsOf: repoData)).flatMap { buildSportWidgetSnapshot(sportJSON: $0) }
let now = Date()
let entry = SportScheduleEntry(date: now, rows: sportWidgetRows(snapshot: snap, at: now))

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

func render(family: WidgetFamily, size: CGSize, dark: Bool, path: String) {
    let card = SportScheduleWidgetView(entry: entry, familyOverride: family)
        .padding(12) // 模拟系统小组件默认内容边距
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(20)
        .background(Color(nsColor: dark ? .black : NSColor(white: 0.92, alpha: 1)))
        .environment(\.colorScheme, dark ? .dark : .light)
    let hosting = NSHostingView(rootView: card)
    hosting.frame = CGRect(origin: .zero, size: CGSize(width: size.width + 40, height: size.height + 40))
    hosting.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    hosting.layoutSubtreeIfNeeded()
    guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
    hosting.cacheDisplay(in: hosting.bounds, to: rep)
    guard let png = rep.representation(using: .png, properties: [:]) else { return }
    try? png.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
}

render(family: .systemSmall, size: CGSize(width: 155, height: 155), dark: true, path: "/tmp/widget_small_dark.png")
render(family: .systemMedium, size: CGSize(width: 329, height: 155), dark: true, path: "/tmp/widget_medium_dark.png")
render(family: .systemMedium, size: CGSize(width: 329, height: 155), dark: false, path: "/tmp/widget_medium_light.png")