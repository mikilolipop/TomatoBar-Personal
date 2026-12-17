import AppKit
import SwiftUI

extension AppAppearance {
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    static func current(in defaults: UserDefaults = .standard) -> AppAppearance {
        fromRaw(defaults.string(forKey: defaultsKey))
    }

    static func apply(_ appearance: AppAppearance, to app: NSApplication? = NSApp) {
        let target = appearance.nsAppearance
        if Thread.isMainThread {
            app?.appearance = target
        } else {
            DispatchQueue.main.async {
                app?.appearance = target
            }
        }
    }
}

enum Garden {
    /// One source of truth for palette names and RGB values. The SwiftUI charts and the
    /// AppKit-backed native menu swatches are derived from the same entries, so they cannot
    /// silently drift to different shades.
    struct RGB: Equatable {
        let red: Double
        let green: Double
        let blue: Double
    }

    static func isDarkAppearance(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static func dynamicNSColor(
        name: String,
        light: RGB,
        lightAlpha: Double = 1.0,
        dark: RGB,
        darkAlpha: Double = 1.0
    ) -> NSColor {
        NSColor(name: NSColor.Name(name)) { appearance in
            let isDark = isDarkAppearance(appearance)
            let rgb = isDark ? dark : light
            let alpha = isDark ? darkAlpha : lightAlpha
            return NSColor(
                srgbRed: CGFloat(rgb.red),
                green: CGFloat(rgb.green),
                blue: CGFloat(rgb.blue),
                alpha: CGFloat(alpha)
            )
        }
    }

    static func dynamicColor(
        name: String,
        light: RGB,
        lightAlpha: Double = 1.0,
        dark: RGB,
        darkAlpha: Double = 1.0
    ) -> Color {
        Color(nsColor: dynamicNSColor(name: name, light: light, lightAlpha: lightAlpha, dark: dark, darkAlpha: darkAlpha))
    }

    struct PaletteColor {
        let name: String
        let red: Double
        let green: Double
        let blue: Double
        let darkRed: Double
        let darkGreen: Double
        let darkBlue: Double
        let nsColor: NSColor
        let color: Color

        init(
            name: String,
            red: Double,
            green: Double,
            blue: Double,
            darkRed: Double,
            darkGreen: Double,
            darkBlue: Double
        ) {
            self.name = name
            self.red = red
            self.green = green
            self.blue = blue
            self.darkRed = darkRed
            self.darkGreen = darkGreen
            self.darkBlue = darkBlue
            let light = RGB(red: red, green: green, blue: blue)
            let dark = RGB(red: darkRed, green: darkGreen, blue: darkBlue)
            let dynamicNS = Garden.dynamicNSColor(name: "Garden.palette.\(name)", light: light, dark: dark)
            self.nsColor = dynamicNS
            self.color = Color(nsColor: dynamicNS)
        }

        var rgb: RGB { RGB(red: red, green: green, blue: blue) }
        var darkRGB: RGB { RGB(red: darkRed, green: darkGreen, blue: darkBlue) }

        func rgb(isDark: Bool) -> RGB {
            isDark ? darkRGB : rgb
        }

        func nsColor(isDark: Bool) -> NSColor {
            let c = rgb(isDark: isDark)
            return NSColor(srgbRed: CGFloat(c.red), green: CGFloat(c.green), blue: CGFloat(c.blue), alpha: 1)
        }
    }

    static let colorPalette: [PaletteColor] = [
        PaletteColor(name: "番茄红", red: 0.70, green: 0.30, blue: 0.24, darkRed: 234.0 / 255.0, darkGreen: 124.0 / 255.0, darkBlue: 106.0 / 255.0),
        PaletteColor(name: "鼠尾草绿", red: 0.53, green: 0.61, blue: 0.43, darkRed: 155.0 / 255.0, darkGreen: 180.0 / 255.0, darkBlue: 128.0 / 255.0),
        PaletteColor(name: "暖黄", red: 0.81, green: 0.65, blue: 0.34, darkRed: 227.0 / 255.0, darkGreen: 188.0 / 255.0, darkBlue: 107.0 / 255.0),
        PaletteColor(name: "雾蓝", red: 0.48, green: 0.62, blue: 0.66, darkRed: 139.0 / 255.0, darkGreen: 180.0 / 255.0, darkBlue: 191.0 / 255.0),
        PaletteColor(name: "陶土棕", red: 0.71, green: 0.54, blue: 0.40, darkRed: 208.0 / 255.0, darkGreen: 162.0 / 255.0, darkBlue: 124.0 / 255.0),
        PaletteColor(name: "灰紫", red: 0.65, green: 0.59, blue: 0.70, darkRed: 185.0 / 255.0, darkGreen: 172.0 / 255.0, darkBlue: 201.0 / 255.0),
        PaletteColor(name: "豆沙粉", red: 0.75, green: 0.62, blue: 0.54, darkRed: 212.0 / 255.0, darkGreen: 174.0 / 255.0, darkBlue: 154.0 / 255.0),
        PaletteColor(name: "松石绿", red: 0.43, green: 0.54, blue: 0.48, darkRed: 132.0 / 255.0, darkGreen: 174.0 / 255.0, darkBlue: 155.0 / 255.0)
    ]
    static let colors: [Color] = colorPalette.map(\.color)
    static let colorNames: [String] = colorPalette.map(\.name)

    static let paperRGB = RGB(red: 0.97, green: 0.94, blue: 0.88)
    static let surfaceRGB = RGB(red: 0.985, green: 0.965, blue: 0.925)
    static let surfaceMutedRGB = RGB(red: 0.93, green: 0.88, blue: 0.79)
    static let lineRGB = RGB(red: 0.86, green: 0.81, blue: 0.71)
    static let inkRGB = RGB(red: 0.29, green: 0.20, blue: 0.15)
    static let mutedRGB = RGB(red: 0.55, green: 0.47, blue: 0.38)
    static let redRGB = RGB(red: 0.70, green: 0.30, blue: 0.24)

    static let darkPaperRGB = RGB(red: 0x1D / 255.0, green: 0x19 / 255.0, blue: 0x16 / 255.0)
    static let darkSurfaceRGB = RGB(red: 0x28 / 255.0, green: 0x22 / 255.0, blue: 0x1E / 255.0)
    static let darkSubtleSurfaceRGB = RGB(red: 0x24 / 255.0, green: 0x1F / 255.0, blue: 0x1B / 255.0)
    static let darkSurfaceMutedRGB = RGB(red: 0x33 / 255.0, green: 0x2C / 255.0, blue: 0x27 / 255.0)
    static let darkLineRGB = RGB(red: 0x46 / 255.0, green: 0x3C / 255.0, blue: 0x34 / 255.0)
    static let darkInkRGB = RGB(red: 0xF2 / 255.0, green: 0xE9 / 255.0, blue: 0xDC / 255.0)
    static let darkMutedRGB = RGB(red: 0xB8 / 255.0, green: 0xA8 / 255.0, blue: 0x96 / 255.0)
    static let darkRedRGB = RGB(red: 0xEA / 255.0, green: 0x7C / 255.0, blue: 0x6A / 255.0)
    static let darkRedFillRGB = RGB(red: 0xBF / 255.0, green: 0x4D / 255.0, blue: 0x3C / 255.0)
    static let darkOnAccentRGB = RGB(red: 0xFD / 255.0, green: 0xF8 / 255.0, blue: 0xF2 / 255.0)

    static let mutedPalette = PaletteColor(
        name: "未分类",
        red: 0.55,
        green: 0.47,
        blue: 0.38,
        darkRed: 184.0 / 255.0,
        darkGreen: 166.0 / 255.0,
        darkBlue: 146.0 / 255.0
    )

    static let paperNSColor = dynamicNSColor(name: "Garden.paper", light: paperRGB, dark: darkPaperRGB)
    static let paper = Color(nsColor: paperNSColor)
    static let ink = dynamicColor(name: "Garden.ink", light: inkRGB, dark: darkInkRGB)
    static let muted = dynamicColor(name: "Garden.muted", light: mutedRGB, dark: darkMutedRGB)
    static let red = dynamicColor(name: "Garden.red", light: redRGB, dark: darkRedRGB)
    static let redFill = dynamicColor(name: "Garden.redFill", light: redRGB, dark: darkRedFillRGB)
    static let onAccent = dynamicColor(name: "Garden.onAccent", light: paperRGB, dark: darkOnAccentRGB)
    static let line = dynamicColor(name: "Garden.line", light: lineRGB, dark: darkLineRGB)
    // Shared surfaces/radii for the main window and menu-bar popover. Keeping these
    // tokens here prevents the two UI surfaces from drifting into separate visual systems.
    static let surface = dynamicColor(name: "Garden.surface", light: surfaceRGB, dark: darkSurfaceRGB)
    static let surfaceMuted = dynamicColor(name: "Garden.surfaceMuted", light: surfaceMutedRGB, dark: darkSurfaceMutedRGB)

    static let cardSurface = dynamicColor(name: "Garden.cardSurface", light: surfaceRGB, lightAlpha: 0.36, dark: darkSurfaceRGB)
    static let cardSurfaceLower = dynamicColor(name: "Garden.cardSurfaceLower", light: surfaceRGB, lightAlpha: 0.30, dark: darkSurfaceRGB)
    static let projectHeaderSurface = dynamicColor(name: "Garden.projectHeaderSurface", light: surfaceRGB, lightAlpha: 0.55, dark: darkSurfaceRGB)
    static let projectBodySurface = dynamicColor(name: "Garden.projectBodySurface", light: surfaceRGB, lightAlpha: 0.24, dark: darkSubtleSurfaceRGB)
    static let looseBodySurface = dynamicColor(name: "Garden.looseBodySurface", light: surfaceRGB, lightAlpha: 0.15, dark: darkSubtleSurfaceRGB)
    static let popoverNextSurface = dynamicColor(name: "Garden.popoverNextSurface", light: lineRGB, lightAlpha: 0.16, dark: darkSubtleSurfaceRGB)
    static let popoverNextRowSurface = dynamicColor(name: "Garden.popoverNextRowSurface", light: surfaceRGB, lightAlpha: 0.72, dark: darkSurfaceRGB)
    static let cardBorder = dynamicColor(name: "Garden.cardBorder", light: lineRGB, lightAlpha: 0.34, dark: darkLineRGB)
    static let projectBorder = dynamicColor(name: "Garden.projectBorder", light: lineRGB, lightAlpha: 0.40, dark: darkLineRGB)
    static let looseBorder = dynamicColor(name: "Garden.looseBorder", light: lineRGB, lightAlpha: 0.30, dark: darkLineRGB)
    static let inputBorder = dynamicColor(name: "Garden.inputBorder", light: lineRGB, lightAlpha: 0.85, dark: darkLineRGB)
    static let pillTrack = dynamicColor(name: "Garden.pillTrack", light: lineRGB, lightAlpha: 0.30, dark: darkSurfaceMutedRGB)
    static let chipMutedBackground = dynamicColor(name: "Garden.chipMutedBackground", light: lineRGB, lightAlpha: 0.40, dark: darkSurfaceMutedRGB)
    static let projectPillBackground = dynamicColor(name: "Garden.projectPillBackground", light: surfaceRGB, lightAlpha: 0.90, dark: darkSurfaceMutedRGB)
    static let rowHover = dynamicColor(name: "Garden.rowHover", light: lineRGB, lightAlpha: 0.20, dark: darkSurfaceMutedRGB)
    static let hoverCapsuleSurface = dynamicColor(name: "Garden.hoverCapsuleSurface", light: paperRGB, lightAlpha: 0.95, dark: darkPaperRGB, darkAlpha: 0.96)
    static let heatmapEmpty = dynamicColor(name: "Garden.heatmapEmpty", light: lineRGB, lightAlpha: 0.32, dark: darkLineRGB, darkAlpha: 0.42)
    static let swatchStrokeNSColor = dynamicNSColor(
        name: "Garden.swatchStroke",
        light: RGB(red: 0, green: 0, blue: 0),
        lightAlpha: 0.14,
        dark: RGB(red: 1, green: 1, blue: 1),
        darkAlpha: 0.20
    )
    static let cornerSmall: CGFloat = 7
    static let cornerMedium: CGFloat = 10
    static let cornerLarge: CGFloat = 14
    /// Categories offered in the record editor. These are suggestions only: choosing one
    /// tags that record and nothing else — no sample records, no edits to existing ones,
    /// no invented statistics.
    ///
    /// Order is load-bearing. `color()` indexes `colors` by position in this array, so
    /// reordering or inserting an entry would silently recolour records the user has
    /// already tagged. Append new suggestions at the end only.
    static let suggestedCategories = ["材料力学", "建模", "英语", "编程", "阅读", "数学", "写作"]
    /// FNV-1a over the folded tag identity, shared by color() and symbol() so a category's
    /// colour and fallback glyph are both stable for a given name.
    private static func hashOf(_ name: String) -> UInt64 {
        FocusRecord.tagIdentity(name).utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
    /// Glyphs for categories outside the named set. Hashing means different custom
    /// categories look different; before this, every one of them collapsed onto a single
    /// grid glyph, which made the day tiles and the editor preview carry no information.
    /// Deliberately disjoint from the named symbols so a custom tag never looks like one
    /// of the seven.
    static let symbolFallbacks = ["tag", "book", "paintbrush", "figure.walk", "music.note",
                                  "globe", "camera", "cup.and.saucer", "gamecontroller", "star"]
    /// Offered by the editor's icon picker. `symbol` is what gets stored per category in
    /// FocusState.categoryStyles; `label` exists only for the menu.
    struct SymbolChoice: Identifiable {
        let symbol: String
        let label: String
        var id: String { symbol }
    }
    static let palette: [SymbolChoice] = [
        SymbolChoice(symbol: "book.closed", label: "书本"), SymbolChoice(symbol: "leaf", label: "叶子"),
        SymbolChoice(symbol: "headphones", label: "耳机"), SymbolChoice(symbol: "laptopcomputer", label: "电脑"),
        SymbolChoice(symbol: "function", label: "函数"), SymbolChoice(symbol: "pencil", label: "铅笔"),
        SymbolChoice(symbol: "tag", label: "标签"), SymbolChoice(symbol: "book", label: "书"),
        SymbolChoice(symbol: "paintbrush", label: "画笔"), SymbolChoice(symbol: "figure.walk", label: "步行"),
        SymbolChoice(symbol: "music.note", label: "音乐"), SymbolChoice(symbol: "globe", label: "地球"),
        SymbolChoice(symbol: "camera", label: "相机"), SymbolChoice(symbol: "cup.and.saucer", label: "杯子"),
        SymbolChoice(symbol: "gamecontroller", label: "游戏"), SymbolChoice(symbol: "star", label: "星星"),
        SymbolChoice(symbol: "gearshape", label: "齿轮")
    ]
    static func symbol(_ name: String) -> String {
        if name == "未分类" { return "square.grid.2x2" }
        switch name {
        case "材料力学", "阅读": return "book.closed"
        case "建模": return "leaf"
        case "英语": return "headphones"
        case "编程": return "laptopcomputer"
        case "数学": return "function"
        case "写作": return "pencil"
        case "机械", "工程": return "gearshape"
        default: return symbolFallbacks[Int(hashOf(name) % UInt64(symbolFallbacks.count))]
        }
    }
    static func paletteColor(for name: String, styles: [String: String] = [:]) -> PaletteColor {
        if let index = FocusState.styleColorIndex(in: styles, forCategory: name),
           colorPalette.indices.contains(index) {
            return colorPalette[index]
        }
        if name == "未分类" { return mutedPalette }
        if let index = suggestedCategories.firstIndex(of: name) { return colorPalette[index] }
        return colorPalette[Int(hashOf(name) % UInt64(colorPalette.count))]
    }

    static func color(_ name: String) -> Color {
        paletteColor(for: name).color
    }

    static func color(_ name: String, styles: [String: String]) -> Color {
        paletteColor(for: name, styles: styles).color
    }

    private static func linearizeSRGB(_ channel: Double) -> Double {
        let clamped = min(max(channel, 0), 1)
        return clamped <= 0.04045 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
    }

    static func relativeLuminance(_ rgb: RGB) -> Double {
        0.2126 * linearizeSRGB(rgb.red)
            + 0.7152 * linearizeSRGB(rgb.green)
            + 0.0722 * linearizeSRGB(rgb.blue)
    }

    static func blended(_ foreground: RGB, alpha: Double, over background: RGB = paperRGB) -> RGB {
        let a = min(max(alpha, 0), 1)
        return RGB(
            red: a * foreground.red + (1 - a) * background.red,
            green: a * foreground.green + (1 - a) * background.green,
            blue: a * foreground.blue + (1 - a) * background.blue
        )
    }

    static func contrastRatio(_ lhs: RGB, _ rhs: RGB) -> Double {
        let l1 = relativeLuminance(lhs)
        let l2 = relativeLuminance(rhs)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    static func prefersDarkForeground(for background: RGB, opacity: Double = 0.85) -> Bool {
        prefersDarkForeground(for: background, opacity: opacity, isDark: false)
    }

    static func prefersDarkForeground(for background: RGB, opacity: Double = 0.85, isDark: Bool) -> Bool {
        let base = isDark ? darkSurfaceRGB : paperRGB
        let darkFg = isDark ? darkPaperRGB : inkRGB
        let lightFg = isDark ? darkOnAccentRGB : paperRGB
        let composite = blended(background, alpha: opacity, over: base)
        return contrastRatio(composite, darkFg) >= contrastRatio(composite, lightFg)
    }

    static func foregroundColor(for category: String, styles: [String: String] = [:], opacity: Double = 0.85, isDark: Bool = false) -> Color {
        let bg = paletteColor(for: category, styles: styles).rgb(isDark: isDark)
        let fg: RGB
        if prefersDarkForeground(for: bg, opacity: opacity, isDark: isDark) {
            fg = isDark ? darkPaperRGB : inkRGB
        } else {
            fg = isDark ? darkOnAccentRGB : paperRGB
        }
        return Color(.sRGB, red: fg.red, green: fg.green, blue: fg.blue, opacity: 1)
    }

    static func foregroundNSColor(for paletteColor: PaletteColor, opacity: Double = 1.0, isDark: Bool = false) -> NSColor {
        let bg = paletteColor.rgb(isDark: isDark)
        let fg: RGB
        if prefersDarkForeground(for: bg, opacity: opacity, isDark: isDark) {
            fg = isDark ? darkPaperRGB : inkRGB
        } else {
            fg = isDark ? darkOnAccentRGB : paperRGB
        }
        return NSColor(srgbRed: CGFloat(fg.red), green: CGFloat(fg.green), blue: CGFloat(fg.blue), alpha: 1)
    }
}

/// Keep small actions optically consistent while giving each a usable macOS hit area.
struct GardenActionIcon: View {
    let name: String
    var pointSize: CGFloat = 14
    var color: Color = Garden.muted
    var targetSize: CGFloat = 24

    var body: some View {
        Image(systemName: name)
            .font(.system(size: pointSize, weight: .medium))
            .foregroundColor(color)
            .frame(width: targetSize, height: targetSize)
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }
}

struct GardenArt: View {
    let name: String
    @ObservedObject var activity: WindowActivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("gentleAnimations") private var animations = true
    var body: some View {
        // The tomato is always static. Its breathing scaleEffect re-rasterised the
        // hard-edged art a few percent every 0.16s; nearest-neighbour resampling made
        // the pixel grid visibly crawl. Plants keep a light base-anchored sway, which
        // survives resampling gracefully.
        if name == "PixelTomato" {
            Image(name).resizable().interpolation(.none).scaledToFit()
                .accessibilityHidden(true)
        } else {
            TimelineView(.animation(minimumInterval: 0.16, paused: !activity.visible || activity.paused || reduceMotion || !animations)) { context in
                let moving = activity.visible && !activity.paused && !reduceMotion && animations
                let wave = moving ? sin(context.date.timeIntervalSinceReferenceDate * 1.5) : 0
                Image(name).resizable().interpolation(.none).scaledToFit()
                    .rotationEffect(.degrees(wave * 1.8), anchor: .bottom)
            }.accessibilityHidden(true)
        }
    }
}

struct FocusChart: View {
    let summary: FocusSummary
    let styles: [String: String]
    @ObservedObject var activity: WindowActivity
    @AppStorage("gentleAnimations") private var animations = true
    let period: FocusPeriod
    let onDay: (Date) -> Void
    let onRecord: (FocusRecord) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }
    private let calendar = Calendar.current
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(period == .day ? "专注足迹" : period == .week ? "这一周，慢慢积累" : "这个月的专注日历")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                Text("\(summary.records.count) 段").font(.caption).foregroundColor(Garden.muted)
            }
            if period == .day { dayChart }
            else if period == .week { weekChart }
            else { monthChart }
        }.foregroundColor(Garden.ink)
            .animation(!reduceMotion && animations && activity.visible && !activity.paused ? .easeInOut(duration: 0.25) : nil, value: summary.records.map(\.id))
    }
    private var dayTimedRecords: [FocusRecord] {
        summary.records.filter { $0.precision == .timedSegments }
    }
    private var dayDurationOnlyRecords: [FocusRecord] {
        summary.records.filter { $0.precision == .durationOnly }
    }
    private func rows(width: CGFloat) -> [[FocusRecord]] {
        var result: [[FocusRecord]] = [[]]
        var used: CGFloat = 0
        for record in dayTimedRecords {
            let size = tileWidth(record, available: width)
            if used > 0 && used + 8 + size > width { result.append([]); used = 0 }
            result[result.count - 1].append(record)
            used += size + (used > 0 ? 8 : 0)
        }
        return result
    }
    private func tileWidth(_ record: FocusRecord, available: CGFloat) -> CGFloat {
        min(max(1, available), max(74, min(200, CGFloat(record.seconds(in: summary.interval) / 60) * 4.2)))
    }
    private var dayChart: some View {
        GeometryReader { geometry in
            let available = max(1, geometry.size.width - 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if dayTimedRecords.isEmpty {
                        Text(summary.records.isEmpty
                             ? "还没有足迹。完成一段专注后，它会留在这里。"
                             : "当日仅有未指定时段的分钟补录（不绘入小时块）。")
                            .font(.system(size: 13)).foregroundColor(Garden.muted)
                            .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .center)
                    }
                    ForEach(Array(rows(width: available).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 8) {
                            ForEach(row) { record in
                                let width = tileWidth(record, available: available)
                                let shortDur = focusDuration(record.seconds(in: summary.interval))
                                let symbol = FocusState.styleSymbol(in: styles, forCategory: record.category) ?? Garden.symbol(record.category)
                                Button { onRecord(record) } label: {
                                    Group {
                                        if width >= 122 {
                                            HStack(spacing: 7) {
                                                Image(systemName: symbol)
                                                    .font(.system(size: 18, weight: .medium))
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(record.category)
                                                        .font(.system(size: 12, weight: .semibold))
                                                        .lineLimit(1)
                                                    Text(shortDur)
                                                        .font(.system(size: 10))
                                                        .opacity(isDark ? 1.0 : 0.88)
                                                        .lineLimit(1)
                                                }
                                            }
                                        } else {
                                            VStack(spacing: 2) {
                                                Image(systemName: symbol)
                                                    .font(.system(size: 16, weight: .medium))
                                                Text(record.category)
                                                    .font(.system(size: 10.5, weight: .semibold))
                                                    .lineLimit(1)
                                                Text(shortDur)
                                                    .font(.system(size: 9.5))
                                                    .opacity(isDark ? 1.0 : 0.86)
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                    .foregroundColor(Garden.foregroundColor(for: record.category, styles: styles, opacity: 0.85, isDark: isDark))
                                    .padding(.horizontal, 5)
                                    .frame(width: width, height: 64)
                                    .background(Garden.color(record.category, styles: styles).opacity(0.85))
                                    .cornerRadius(5)
                                }.buttonStyle(.plain).help("\(record.name) · \(record.category) · \(shortDur)")
                                    .accessibilityLabel("编辑专注：\(record.name)")
                            }
                        }
                    }
                    if !dayDurationOnlyRecords.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("未指定时段补录（计入总计，不绘入小时块）")
                                .font(.caption2)
                                .foregroundColor(Garden.muted)
                            ForEach(dayDurationOnlyRecords) { record in
                                Button { onRecord(record) } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(Garden.color(record.category, styles: styles))
                                            .frame(width: 7, height: 7)
                                        Text(record.name)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(1)
                                        Text(focusDuration(record.seconds(in: summary.interval)))
                                            .font(.caption.monospacedDigit())
                                            .foregroundColor(Garden.muted)
                                        if record.isEstimated {
                                            Text("估计")
                                                .font(.caption2)
                                                .foregroundColor(Garden.muted)
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(Garden.chipMutedBackground)
                                                .cornerRadius(3)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(Garden.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Garden.cornerSmall)
                                            .stroke(Garden.line, lineWidth: 1)
                                    )
                                    .cornerRadius(Garden.cornerSmall)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 4)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
            }
        }
    }
    private var weekChart: some View {
        GeometryReader { geometry in
            HStack(alignment: .bottom, spacing: 14) {
                ForEach(summary.days) { day in
                    Button { onDay(day.date) } label: {
                        VStack(spacing: 7) {
                            Text(day.seconds > 0 ? "\(day.reportedSeconds / 60)分" : "—")
                                .font(.system(size: 11)).foregroundColor(Garden.muted)
                            VStack(spacing: 0) {
                                ForEach(day.categories.reversed()) { category in
                                    Rectangle().fill(Garden.color(category.name, styles: styles).opacity(isDark ? 0.88 : 0.78))
                                        .frame(height: CGFloat(category.seconds / max(1, summary.days.map(\.seconds).max() ?? 1)) * max(20, geometry.size.height - 66))
                                }
                            }.frame(maxWidth: .infinity).frame(height: max(20, geometry.size.height - 64), alignment: .bottom)
                            Text(day.date, format: .dateTime.weekday(.abbreviated)).font(.system(size: 12))
                            Text(day.date, format: .dateTime.day()).font(.system(size: 10)).foregroundColor(Garden.muted)
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(day.date > Date())
                        .help("\(day.date.formatted(date: .abbreviated, time: .omitted)) · \(focusDuration(TimeInterval(day.reportedSeconds)))")
                }
            }
        }
    }
    private var monthChart: some View {
        let offset = (calendar.component(.weekday, from: summary.interval.start) + 5) % 7
        let maxSeconds = max(1, summary.days.map(\.seconds).max() ?? 1)
        return GeometryReader { geometry in
        let rowCount = (offset + summary.days.count + 6) / 7
        // Reserve the actual weekday/legend heights and grid gaps. A minimum cell
        // height here used to force the last week out of its card and over the records.
        let gridHeight = max(0, geometry.size.height - 36 - CGFloat(rowCount - 1) * 5)
        let cellHeight = min(34, gridHeight / CGFloat(rowCount))
        VStack(spacing: 5) {
            HStack { ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { Text($0).font(.caption).frame(maxWidth: .infinity) } }
                .foregroundColor(Garden.muted)
                .frame(height: 14)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 5) {
                ForEach(0..<offset, id: \.self) { _ in Color.clear.frame(height: cellHeight) }
                ForEach(summary.days) { day in
                    Button { onDay(day.date) } label: {
                        Text("\(calendar.component(.day, from: day.date))").font(.system(size: 12, weight: calendar.isDateInToday(day.date) ? .bold : .regular))
                            .frame(maxWidth: .infinity).frame(height: cellHeight)
                            .background(RoundedRectangle(cornerRadius: 3).fill(day.seconds > 0 ? (isDark ? Garden.redFill.opacity(0.20 + 0.60 * day.seconds / maxSeconds) : Garden.red.opacity(0.12 + 0.56 * day.seconds / maxSeconds)) : Garden.heatmapEmpty))
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(calendar.isDateInToday(day.date) ? Garden.red : .clear, lineWidth: 1))
                    }.buttonStyle(.plain).disabled(day.date > Date()).opacity(day.date > Date() ? 0.35 : 1)
                        .help("\(day.date.formatted(date: .abbreviated, time: .omitted)) · \(focusDuration(TimeInterval(day.reportedSeconds)))")
                        .accessibilityLabel("\(day.date.formatted(date: .abbreviated, time: .omitted))，专注\(focusDuration(TimeInterval(day.reportedSeconds)))")
                }
            }
            HStack(spacing: 4) {
                Spacer(); Text("少")
                ForEach(0..<5) { index in Rectangle().fill(isDark ? Garden.redFill.opacity(0.20 + Double(index) * 0.15) : Garden.red.opacity(0.12 + Double(index) * 0.14)).frame(width: 13, height: 9) }
                Text("多")
            }.font(.caption2).foregroundColor(Garden.muted)
                .frame(height: 12)
        }
        }
    }
}

struct ActivityPlot: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("gentleAnimations") private var animate = true
    let summary: FocusSummary
    let period: FocusPeriod
    let select: (Date) -> Void

    private var values: [Double] {
        switch period {
        case .day:
            var hours = Array(repeating: 0.0, count: 24)
            // Walk absolute hours to keep both occurrences on a fall-back day.
            var start = summary.interval.start
            while start < summary.interval.end {
                let end = min(summary.interval.end, start.addingTimeInterval(3600))
                let range = DateInterval(start: start, end: end)
                let index = Calendar.current.component(.hour, from: start)
                hours[index] += summary.records.reduce(0) {
                    $0 + ($1.precision == .durationOnly ? 0 : $1.seconds(in: range))
                }
                start = end
            }
            return hours
        case .year:
            var months = Array(repeating: 0.0, count: 12)
            for day in summary.days {
                let index = Calendar.current.component(.month, from: day.date) - 1
                if months.indices.contains(index) { months[index] += day.seconds }
            }
            return months
        case .week, .month: return summary.days.map(\.seconds)
        }
    }

    private func label(_ i: Int) -> String {
        switch period {
        case .day: return i % 6 == 0 ? String(format: "%02d:00", i) : ""
        case .week: return ["一","二","三","四","五","六","日"][i % 7]
        case .month: return i == 0 || (i + 1) % 5 == 0 ? String(i + 1) : ""
        case .year: return String(i + 1)
        }
    }

    var body: some View {
        let data = values
        let largest = data.max() ?? 0
        let unit = largest > 0 && largest <= 1800 ? 60.0 : 3600.0
        let peak = max(1, ceil(largest / unit))
        let axis = String(Int(peak)) + (unit == 60 ? "分" : "h")
        VStack(spacing: 4) {
            GeometryReader { geo in
                let height = max(1, geo.size.height - 24)
                let width = max(1, (geo.size.width - 32) / CGFloat(data.count))
                ZStack(alignment: .topLeading) {
                    ForEach(0...4, id: \.self) { i in
                        Rectangle().fill(Garden.line).frame(width: geo.size.width - 30, height: 1)
                            .offset(y: height * Double(i) / 4)
                    }
                    Text(axis).position(x: geo.size.width - 12, y: 4)
                    Text("0").position(x: geo.size.width - 12, y: height)
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(data.indices, id: \.self) { i in
                            let amount = data[i]
                            let title = label(i)
                            Button {
                                let unit: Calendar.Component = period == .year ? .month : .day
                                if period != .day, let d = Calendar.current.date(byAdding: unit, value: i, to: summary.interval.start), d <= Date() {
                                    select(d)
                                }
                            } label: {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(LinearGradient(colors: [Garden.redFill, Garden.redFill.opacity(0.58)],
                                                         startPoint: .top, endPoint: .bottom))
                                    .frame(width: max(1, width * 0.68), height: amount == 0 ? 0 : max(2,height * amount / (peak * unit)))
                                    .animation(reduced || !animate ? nil : .easeOut(duration: 0.24), value: amount / (peak * unit))
                                    .frame(width: width, height: height, alignment: .bottom)
                                    .contentShape(Rectangle())
                                    .overlay(alignment: .bottom) {
                                        Text(title).fixedSize().offset(x: period == .day ? 9 : 0, y: 19)
                                    }
                            }.buttonStyle(.plain)
                                .help(focusDuration(amount.rounded()))
                                .accessibilityLabel("\(i + (period == .day ? 0 : 1)) · " + focusDuration(amount.rounded()))
                        }
                    }
                }.font(.system(size: 10).monospacedDigit()).foregroundColor(Garden.muted)
            }
            if period == .day && summary.records.contains(where: { $0.precision == .durationOnly }) {
                Text("仅时长补录已计入总计，无具体时段").font(.caption2).foregroundColor(Garden.muted)
            }
        }.padding(14).background(Garden.surfaceMuted.opacity(0.55)).cornerRadius(12)
    }
}
