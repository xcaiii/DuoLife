import SwiftUI
import AppKit

public enum MainCanvasMode: String, CaseIterable, Identifiable, Sendable {
    case calendar = "calendar"
    case board = "board"
    case linear = "linear"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .calendar: return "月历"
        case .board: return "看板"
        case .linear: return "Linear"
        }
    }

    public var icon: String {
        switch self {
        case .calendar: return "calendar"
        case .board: return "rectangle.split.3x1"
        case .linear: return "square.stack.3d.up"
        }
    }
}

public struct MainView: View {
    @Environment(CalendarDataManager.self) private var dataManager
    @Environment(LinearDataManager.self) private var linearManager
    @Binding private var showingCreateSheet: Bool
    @State private var showingFilterPopover: Bool = false
    @State private var showingGlobalSearch: Bool = false
    @State private var showingLinearSettings: Bool = false
    @AppStorage("DuoLife.SidebarOpen") private var isSidebarOpen = false
    @State private var canvasMode: MainCanvasMode = {
        if let raw = UserDefaults.standard.string(forKey: "DuoLife.MainCanvasMode"),
           let mode = MainCanvasMode(rawValue: raw) {
            return mode
        }
        return .calendar
    }()
    @State private var boardGrouping: BoardGroupingMode = {
        if let raw = UserDefaults.standard.string(forKey: "DuoLife.BoardGroupingMode"),
           let mode = BoardGroupingMode(rawValue: raw) {
            return mode
        }
        return .workflow
    }()
    @State private var boardHighPriorityOnly: Bool = false
    @State private var sidebarWidth: Double = {
        let saved = UserDefaults.standard.double(forKey: "DuoLife.RightSidebarWidth")
        return saved > 0 ? saved : 320.0
    }()

    public init(showingCreateSheet: Binding<Bool>) {
        self._showingCreateSheet = showingCreateSheet
    }

    public var body: some View {
        Group {
            if !dataManager.isAuthorized {
                PermissionRequestView()
            } else {
                GeometryReader { windowGeo in
                    // 保证主画布至少保留 650pt 宽度，避免拖拽侧栏或缩至最小窗口时顶栏按钮重叠
                    let dynamicMaxSidebarWidth = max(260.0, min(460.0, windowGeo.size.width - 650.0))
                    let effectiveSidebarWidth = max(260.0, min(dynamicMaxSidebarWidth, CGFloat(sidebarWidth)))

                    HStack(spacing: 0) {
                        // MARK: - 1. 左侧：综合任务侧边栏 (顶栏含交通灯安全区与 ⌘B 折叠，下方为单日日程 + 待办池)
                        if isSidebarOpen {
                            LeftUtilitySidebar(
                                isSidebarOpen: $isSidebarOpen,
                                onCreateItem: { showingCreateSheet = true }
                            )
                                .frame(width: effectiveSidebarWidth)
                                .clipped()

                            // 左右分栏调节手柄（往右拉加宽左侧栏，往左拉收窄）
                            VerticalSplitDivider(
                                sidebarWidth: $sidebarWidth,
                                minWidth: 260,
                                maxWidth: dynamicMaxSidebarWidth
                            )
                        }

                        // MARK: - 2. 右侧：核心主画布（月历连续沙盘 / 待办看板 / Linear 一键切换）
                        VStack(spacing: 0) {
                            CalendarTopBar(
                                showingFilterPopover: $showingFilterPopover,
                                showingGlobalSearch: $showingGlobalSearch,
                                showingLinearSettings: $showingLinearSettings,
                                isSidebarOpen: $isSidebarOpen,
                                canvasMode: $canvasMode,
                                boardGrouping: $boardGrouping,
                                boardHighPriorityOnly: $boardHighPriorityOnly
                            )
                            .background(Theme.calendarCanvasBackground)
                            .zIndex(20)

                            Rectangle()
                                .fill(Theme.gridBorderColor)
                                .frame(height: 0.5)
                                .zIndex(20)

                            Group {
                                switch canvasMode {
                                case .calendar:
                                    MonthGridView()
                                case .board:
                                    TodoBoardView(
                                        groupingMode: boardGrouping,
                                        highPriorityOnly: boardHighPriorityOnly
                                    )
                                case .linear:
                                    LinearWorkspaceView(showingSettings: $showingLinearSettings)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.calendarCanvasBackground)
                    }
                }
            }
        }
        .frame(minWidth: 960, minHeight: 640)
        .ignoresSafeArea()
        .sheet(isPresented: $showingGlobalSearch) {
            GlobalSearchView(onJumpToDate: { targetDate in
                if canvasMode != .calendar {
                    canvasMode = .calendar
                    UserDefaults.standard.set(MainCanvasMode.calendar.rawValue, forKey: "DuoLife.MainCanvasMode")
                }
                dataManager.selectDate(targetDate, scrollIfNeeded: true)
            })
        }
        .sheet(isPresented: $showingCreateSheet) {
            ItemEditSheet(item: nil, defaultDate: dataManager.selectedDate)
                .id(dataManager.selectedDate)
        }
        .sheet(isPresented: $showingLinearSettings) {
            LinearSettingsSheet()
                .environment(linearManager)
        }
        .onChange(of: canvasMode) { _, newMode in
            UserDefaults.standard.set(newMode.rawValue, forKey: "DuoLife.MainCanvasMode")
        }
        .onChange(of: boardGrouping) { _, newGrouping in
            UserDefaults.standard.set(newGrouping.rawValue, forKey: "DuoLife.BoardGroupingMode")
        }
        .onAppear {
            dataManager.checkCurrentAuthorization()
        }
    }
}

// MARK: - 左侧综合任务中枢 (顶栏承接交通灯与折叠按钮，下方为单日日程 + 待办池，高度可自由拖拽调节)

private struct LeftUtilitySidebar: View {
    @Binding var isSidebarOpen: Bool
    let onCreateItem: () -> Void
    @State private var splitRatio: Double = {
        let saved = UserDefaults.standard.double(forKey: "DuoLife.RightSidebarSplitRatio")
        return saved > 0 ? saved : 0.48
    }()

    var body: some View {
        VStack(spacing: 0) {
            // 侧边栏顶栏 (56pt，与右侧主顶栏底部分割线像素级对齐)
            HStack(spacing: 8) {
                // macOS 交通灯占位安全区 (78pt)
                Color.clear
                    .frame(width: 78, height: 32)

                Spacer(minLength: 4)

                // 左侧栏折叠按钮 (⌘B)
                Button(action: {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        isSidebarOpen = false
                    }
                }) {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.05))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help("隐藏左侧边栏 (⌘B)")
                .keyboardShortcut("b", modifiers: [.command])
            }
            .padding(.trailing, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(height: 56)

            Rectangle()
                .fill(Theme.gridBorderColor)
                .frame(height: 0.5)

            GeometryReader { geo in
                let totalH = geo.size.height
                let dividerH: CGFloat = 9
                let minTop: CGFloat = 120
                let minBottom: CGFloat = 120
                let availableH = max(minTop + minBottom, totalH - dividerH)
                let topHeight = max(minTop, min(availableH - minBottom, availableH * CGFloat(splitRatio)))
                let bottomHeight = max(minBottom, totalH - topHeight - dividerH)

                VStack(spacing: 0) {
                    // 上半部分：选定单日/今日日程规划
                    DayAgendaView(onCreateItem: onCreateItem)
                        .frame(height: topHeight)
                        .clipped()

                    // 水平可拖拽高度调节分割线
                    HorizontalSplitDivider(
                        splitRatio: $splitRatio,
                        totalHeight: totalH,
                        minTopHeight: minTop,
                        minBottomHeight: minBottom
                    )

                    // 下半部分：未排期待办池 (快速添加 + 清单分组与拖拽)
                    BacklogView()
                        .frame(height: bottomHeight)
                        .clipped()
                }
            }
        }
        .background(Theme.sidebarBackground)
    }
}

// MARK: - 左右分栏可拖拽微米分割条

private struct VerticalSplitDivider: View {
    @Binding var sidebarWidth: Double
    let minWidth: CGFloat
    let maxWidth: CGFloat

    @State private var isHovered: Bool = false
    @State private var isDragging: Bool = false
    @State private var dragInitialWidth: CGFloat = 340.0

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Theme.gridBorderColor)
                .frame(width: 0.5)

            if isHovered || isDragging {
                Rectangle()
                    .fill(Theme.accent.opacity(0.6))
                    .frame(width: 1.5)
            }
        }
        .frame(width: 8)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
            if hovering || isDragging {
                NSCursor.resizeLeftRight.set()
            } else {
                NSCursor.arrow.set()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if !isDragging {
                        isDragging = true
                        dragInitialWidth = CGFloat(sidebarWidth)
                        NSCursor.resizeLeftRight.set()
                    }
                    // 左侧栏：往右拉（translation.width 为正）增加侧栏宽度，往左拉减少
                    let newWidth = dragInitialWidth + value.translation.width
                    let clamped = max(minWidth, min(maxWidth, newWidth))
                    sidebarWidth = Double(clamped)
                }
                .onEnded { _ in
                    isDragging = false
                    UserDefaults.standard.set(sidebarWidth, forKey: "DuoLife.RightSidebarWidth")
                    if !isHovered {
                        NSCursor.arrow.set()
                    }
                }
        )
        .onTapGesture(count: 2) {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                sidebarWidth = 320.0 // 双击恢复经典宽度
                UserDefaults.standard.set(320.0, forKey: "DuoLife.RightSidebarWidth")
            }
        }
    }
}

// MARK: - 上下分栏可拖拽微米分割条

private struct HorizontalSplitDivider: View {
    @Binding var splitRatio: Double
    let totalHeight: CGFloat
    let minTopHeight: CGFloat
    let minBottomHeight: CGFloat

    @State private var isHovered: Bool = false
    @State private var isDragging: Bool = false
    @State private var dragInitialTop: CGFloat = 0.0

    var body: some View {
        ZStack {
            // 背景与侧栏一致，消除色块割裂感
            Theme.sidebarBackground

            // 细腻水平分割线
            Rectangle()
                .fill(Theme.gridBorderColor)
                .frame(height: 0.5)

            // 居中把手胶囊
            Capsule()
                .fill((isHovered || isDragging) ? Theme.accent : Color.secondary.opacity(0.3))
                .frame(width: 28, height: 3)
        }
        .frame(height: 9)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
            if hovering || isDragging {
                NSCursor.resizeUpDown.set()
            } else {
                NSCursor.arrow.set()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if !isDragging {
                        isDragging = true
                        dragInitialTop = totalHeight * CGFloat(splitRatio)
                        NSCursor.resizeUpDown.set()
                    }
                    let currentTop = dragInitialTop + value.translation.height
                    let clampedTop = max(minTopHeight, min(totalHeight - minBottomHeight, currentTop))
                    if totalHeight > 0 {
                        splitRatio = Double(clampedTop / totalHeight)
                    }
                }
                .onEnded { _ in
                    isDragging = false
                    UserDefaults.standard.set(splitRatio, forKey: "DuoLife.RightSidebarSplitRatio")
                    if !isHovered {
                        NSCursor.arrow.set()
                    }
                }
        )
        .onTapGesture(count: 2) {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                splitRatio = 0.48 // 双击恢复平衡比例
                UserDefaults.standard.set(0.48, forKey: "DuoLife.RightSidebarSplitRatio")
            }
        }
    }
}

// MARK: - 月历一体化顶栏 (CalendarTopBar)

private struct CalendarTopBar: View {
    @Environment(CalendarDataManager.self) private var dataManager
    @Environment(LinearDataManager.self) private var linearManager
    @Binding var showingFilterPopover: Bool
    @Binding var showingGlobalSearch: Bool
    @Binding var showingLinearSettings: Bool
    @Binding var isSidebarOpen: Bool
    @Binding var canvasMode: MainCanvasMode
    @Binding var boardGrouping: BoardGroupingMode
    @Binding var boardHighPriorityOnly: Bool

    private func linearFilter(_ title: String, icon: String, active: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: {
            withAnimation(.easeInOut(duration: 0.14)) {
                toggle()
            }
        }) {
            HStack(spacing: 3) {
                Image(systemName: active ? icon + ".fill" : icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
            }
            .foregroundColor(active ? Theme.emerald : .secondary)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(active ? Theme.emerald.opacity(0.12) : Color.primary.opacity(0.04))
            .cornerRadius(6)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityValue(active ? "已开启" : "已关闭")
    }

    var body: some View {
        HStack(spacing: 8) {
            // 1. 左侧栏收起时，由主顶栏承接 macOS 交通灯安全区与展开侧栏按钮 (⌘B)
            if !isSidebarOpen {
                Color.clear
                    .frame(width: 78, height: 32)

                Button(action: {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        isSidebarOpen = true
                    }
                }) {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.05))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help("展开左侧边栏 (⌘B)")
                .keyboardShortcut("b", modifiers: [.command])

                Rectangle()
                    .fill(Theme.gridBorderColor.opacity(0.8))
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 1)
            }

            // 模式切换 (Work | Life) + 独立设置按钮 (弹窗吸附在此按钮上)
            ModeSelectorMenu(
                showingFilterPopover: $showingFilterPopover,
                onOpenLinearSettings: { showingLinearSettings = true }
            )
                .fixedSize()

            // 主画布视图切换 (月历 ⌘1 | 看板 ⌘2 | Linear ⌘3)
            HStack(spacing: 2) {
                canvasModePill(.calendar, shortcutKey: "1")
                canvasModePill(.board, shortcutKey: "2")
                canvasModePill(.linear, shortcutKey: "3")
            }
            .padding(2.5)
            .background(Color.primary.opacity(0.06))
            .clipShape(Capsule())
            .fixedSize()

            // 垂直微米分割线
            Rectangle()
                .fill(Theme.gridBorderColor.opacity(0.8))
                .frame(width: 1, height: 16)
                .padding(.horizontal, 1)

            // 2. 依当前主画布显示月历导航或看板分组控制
            if canvasMode == .calendar {
                HStack(spacing: 2) {
                    Button(action: {
                        dataManager.navigateToMonth(DateUtils.addMonths(-1, to: dataManager.displayedMonth))
                    }) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(.secondary)
                            .frame(width: 24, height: 24)
                            .background(Color.primary.opacity(0.04))
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help("上个月 (⌘[)")
                    .keyboardShortcut("[", modifiers: [.command])

                    Button(action: {
                        let today = Date()
                        dataManager.navigateToMonth(today)
                        dataManager.selectDate(today, scrollIfNeeded: false)
                    }) {
                        Text("今天")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(Color.primary.opacity(0.06))
                            .foregroundColor(.primary)
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help("回到今天 (⌘T)")
                    .keyboardShortcut("t", modifiers: [.command])

                    Button(action: {
                        dataManager.navigateToMonth(DateUtils.addMonths(1, to: dataManager.displayedMonth))
                    }) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(.secondary)
                            .frame(width: 24, height: 24)
                            .background(Color.primary.opacity(0.04))
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help("下个月 (⌘])")
                    .keyboardShortcut("]", modifiers: [.command])
                }
                .fixedSize()

                // 年月份标题 (例如 "2026年 12月")
                Text(DateUtils.formatMonthHeader(dataManager.displayedMonth))
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.16), value: dataManager.displayedMonth)
            } else if canvasMode == .board {
                // 看板分组切换 (按进度 | 按清单) + 仅看高优
                HStack(spacing: 2) {
                    ForEach(BoardGroupingMode.allCases) { mode in
                        let selected = boardGrouping == mode
                        Button(action: {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
                                boardGrouping = mode
                            }
                        }) {
                            Text(mode.title)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .rounded))
                                .foregroundColor(selected ? .primary : .secondary)
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(selected ? Theme.innerBackground : Color.clear)
                                .cornerRadius(5)
                                .shadow(color: selected ? Color.black.opacity(0.06) : .clear, radius: 1, y: 0.5)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.05))
                .cornerRadius(6)
                .fixedSize()

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        boardHighPriorityOnly.toggle()
                    }
                }) {
                    HStack(spacing: 3) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: 10, weight: .semibold))
                        Text("仅高优")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                    }
                    .foregroundColor(boardHighPriorityOnly ? Theme.rose : .secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(boardHighPriorityOnly ? Theme.rose.opacity(0.12) : Color.primary.opacity(0.04))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help("仅筛选高优先级待办")
            } else {
                // Linear 顶栏：Team 筛选 + 含已完成 + Linear 设置
                if !linearManager.teams.isEmpty {
                    HStack(spacing: 2) {
                        linearTeamPill(title: "全部", teamId: nil)
                        ForEach(linearManager.teams) { team in
                            linearTeamPill(title: team.name, teamId: team.id)
                        }
                    }
                    .padding(2)
                    .background(Color.primary.opacity(0.05))
                    .cornerRadius(6)
                    .fixedSize()
                }

                linearFilter("全部打开", icon: "folder", active: linearManager.showAllProjects) {
                    linearManager.showAllProjects.toggle()
                }
                .help("显示或隐藏当前筛选下没有任务的项目，显示后可拖入任务")

                linearFilter("含已完成", icon: "checkmark.circle", active: linearManager.showCompletedIssues) {
                    linearManager.showCompletedIssues.toggle()
                }
                .help("显示或隐藏已完成/已取消的 Linear 任务")

                Button(action: { showingLinearSettings = true }) {
                    HStack(spacing: 4) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("配置")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                        if !linearManager.hasAPIKey {
                            Circle()
                                .fill(Theme.amber)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(Color.primary.opacity(0.04))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help("配置 Linear Personal API Key 与 Magpie 模型")
            }

            Spacer(minLength: 6)

            // 3. 右侧工具中枢 (全局搜索 + 重新同步)
            HStack(spacing: 6) {
                // 全局搜索 (⌘F)
                Button(action: {
                    showingGlobalSearch = true
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11, weight: .semibold))
                        Text("搜索")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                        Text("⌘F")
                            .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                            .opacity(0.6)
                    }
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(Color.primary.opacity(0.04))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help("全局穿透搜索 (⌘F)")
                .keyboardShortcut("f", modifiers: [.command])

                // 重新同步 (⌘R)
                let isRefreshing = canvasMode == .linear ? linearManager.isLoading : dataManager.isLoading
                Button(action: {
                    Task {
                        if canvasMode == .linear {
                            await linearManager.refresh(forceFull: true)
                        } else {
                            await dataManager.forceRefreshFromSystem()
                        }
                    }
                }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(isRefreshing ? Theme.accent : .secondary)
                        .rotationEffect(.degrees(isRefreshing ? 360 : 0))
                        .animation(isRefreshing ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: isRefreshing)
                        .frame(width: 28, height: 26)
                        .background(Color.primary.opacity(0.04))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help(canvasMode == .linear ? "刷新 Linear 数据 (⌘R)" : "从系统重新同步 (⌘R)")
                .keyboardShortcut("r", modifiers: [.command])
            }
            .fixedSize()
        }
        .padding(.leading, isSidebarOpen ? 14 : 0)
        .padding(.trailing, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(height: 56)
    }

    @ViewBuilder
    private func linearTeamPill(title: String, teamId: String?) -> some View {
        let selected = linearManager.selectedTeamId == teamId
        Button(action: {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
                linearManager.selectedTeamId = teamId
            }
        }) {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .rounded))
                .foregroundColor(selected ? .primary : .secondary)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(selected ? Theme.innerBackground : Color.clear)
                .cornerRadius(5)
                .shadow(color: selected ? Color.black.opacity(0.06) : .clear, radius: 1, y: 0.5)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func canvasModePill(_ mode: MainCanvasMode, shortcutKey: KeyEquivalent) -> some View {
        let isSelected = canvasMode == mode
        Button(action: {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                canvasMode = mode
            }
        }) {
            HStack(spacing: 4) {
                Image(systemName: mode.icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(mode.title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium, design: .rounded))
            }
            .foregroundColor(isSelected ? .primary : .secondary)
            .padding(.horizontal, 9)
            .frame(height: 23)
            .background(isSelected ? Theme.innerBackground : Color.clear)
            .clipShape(Capsule())
            .shadow(color: isSelected ? Color.black.opacity(0.07) : .clear, radius: 1.5, y: 0.5)
        }
        .buttonStyle(.plain)
        .help("\(mode.title)视图 (⌘\(String(shortcutKey.character)))")
        .keyboardShortcut(shortcutKey, modifiers: [.command])
    }
}

private struct PermissionRequestView: View {
    @Environment(CalendarDataManager.self) private var dataManager

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.system(size: 52))
                .foregroundColor(Theme.accent)

            Text("欢迎使用 DuoLife")
                .font(.system(size: 20, weight: .bold, design: .rounded))

            Text("DuoLife 需要访问您的日历与提醒事项，以便将您的日程、带截止日的待办以及未排期的待办池整合至统一界面。数据仅读取与存储在本地和您的 iCloud，无任何第三方服务器传输。")
                .font(.system(size: 13, design: .rounded))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            Button(action: {
                Task {
                    await dataManager.requestAccess()
                }
            }) {
                Text("授权访问日历与提醒事项")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.calendarCanvasBackground)
    }
}
