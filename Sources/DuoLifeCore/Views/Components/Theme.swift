import SwiftUI
import AppKit

public struct Theme {
    // MARK: - 语义化多层级色彩系统 (适配 Black/Dark/Light 模式)

    /// 底层主窗口背景色
    public static let canvasBackground = Color(nsColor: .windowBackgroundColor)

    /// 侧边栏背景色彩 (优雅 Apple 浅灰底，浅色下纯净浅暖灰 #F7F8F9，深色下沉稳深灰 #1C1C1E)
    public static let sidebarBackground = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)
        } else {
            return NSColor(red: 0.968, green: 0.972, blue: 0.976, alpha: 1.0)
        }
    })

    /// 日历核心主画布背景 (Calendar Canvas: 纯净亮白 / 质感深暗)
    public static let calendarCanvasBackground = Color(nsColor: .textBackgroundColor)

    /// 月视图当前月份日期格子背景 (Clean, crisp cell)
    public static let currentMonthCellBackground = Color(nsColor: .textBackgroundColor)

    /// 月视图非当前月份日期格子背景 (极轻微灰阶区分，轻透干净)
    public static let otherMonthCellBackground = Color.primary.opacity(0.028)

    /// 月视图周末列极淡背景 (仿 Apple Calendar macOS 周末列微区分)
    public static let weekendCellBackground = Color.primary.opacity(0.015)

    /// 月视图周末抬头极淡底色（仅区分表头，保持下方日期网格纯净无闪烁）
    public static let weekendHeaderBackground = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(white: 1.0, alpha: 0.038)
        } else {
            return NSColor(red: 0.962, green: 0.965, blue: 0.973, alpha: 1.0)
        }
    })

    /// 月视图周末抬头柔和强调字色（克制暖珊瑚灰，与今日亮红徽章区分而不抢戏）
    public static let weekendHeaderText = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(red: 0.94, green: 0.54, blue: 0.50, alpha: 0.88)
        } else {
            return NSColor(red: 0.76, green: 0.34, blue: 0.30, alpha: 0.85)
        }
    })

    /// 统一微米级发丝网格分割线 (Hairline Grid Border)
    public static let gridBorderColor = Color(nsColor: .separatorColor).opacity(0.36)

    /// 工作日（周五）与周末（周六）列之间的微强分隔线
    public static let weekdayDividerColor = Color(nsColor: .separatorColor).opacity(0.62)

    /// 跨月阶梯分界线 (仿 Apple Calendar macOS 月份边界清晰度)
    public static let monthBoundaryColor = Color(nsColor: .separatorColor).opacity(0.75)

    /// 第一层表面卡片背景色
    public static let cardBackground = Color(nsColor: .controlBackgroundColor)

    /// 第二层内嵌控件/输入框背景色 (白底卡片或深灰卡片)
    public static let innerBackground = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(red: 0.16, green: 0.16, blue: 0.18, alpha: 1.0)
        } else {
            return NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        }
    })

    /// 微光边框线
    public static let cardBorder = Color(nsColor: .separatorColor).opacity(0.3)

    /// 次级细微描边
    public static let innerBorder = Color(nsColor: .separatorColor).opacity(0.25)

    /// 悬停微高亮
    public static let hoverHighlight = Color.primary.opacity(0.035)

    // MARK: - 主题强调色系 (Apple System Palette)
    public static let accent = Color(red: 0.0, green: 0.48, blue: 1.0)   // Apple System Blue #007AFF
    public static let purple = Color(red: 0.62, green: 0.32, blue: 0.88) // Apple System Purple #9F52E0
    public static let amber = Color(red: 1.0, green: 0.58, blue: 0.0)    // Apple System Orange/Amber #FF9500
    public static let emerald = Color(red: 0.2, green: 0.78, blue: 0.35) // Apple System Green #34C759
    public static let rose = Color(red: 1.0, green: 0.23, blue: 0.19)    // Apple System Red #FF3B30
}
// MARK: - 原生清晰多层级卡片修饰器

public struct MultiLayeredCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    public init(cornerRadius: CGFloat = 12) {
        self.cornerRadius = cornerRadius
    }

    public func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Theme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Theme.cardBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
    }
}

public struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    public init(
        material: NSVisualEffectView.Material = .sidebar,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    ) {
        self.material = material
        self.blendingMode = blendingMode
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
        visualEffectView.state = .followsWindowActiveState
        return visualEffectView
    }

    public func updateNSView(_ visualEffectView: NSVisualEffectView, context: Context) {
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
    }
}

public extension View {
    func multiLayeredCard(cornerRadius: CGFloat = 14) -> some View {
        self.modifier(MultiLayeredCardModifier(cornerRadius: cornerRadius))
    }

    func nativeSidebarBackground() -> some View {
        self.background(Theme.sidebarBackground)
    }
}
