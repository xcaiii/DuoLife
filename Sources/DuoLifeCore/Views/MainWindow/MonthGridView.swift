import SwiftUI
import AppKit
import EventKit

public struct MonthGridView: View {
    private struct CreationRequest: Identifiable {
        let days: ClosedRange<Date>
        var id: ClosedRange<Date> { days }
    }

    @State private var creationRequest: CreationRequest? = nil
    @Environment(CalendarDataManager.self) private var dataManager
    @State private var scrollController = CalendarScrollController()
    @State private var itemToEdit: UnifiedItem? = nil
    @State private var popoverDay: Date? = nil

    private let weekDaySymbols = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            // MARK: - 固定星期表头 (工作日与周末抬头分区，像素级对齐下方 7 列)
            weekdayHeaderRow
                .zIndex(10)

            Rectangle()
                .fill(Theme.gridBorderColor)
                .frame(height: 0.5)
                .zIndex(10)

            // MARK: - 无滚动条 120Hz 虚拟连续周流画布 (AppKit 级硬裁剪绘制与点击命中边界)
            ClippedCalendarViewport(
                dataManager: dataManager,
                scrollController: scrollController,
                onSelectDate: { date in
                    dataManager.selectDate(date, scrollIfNeeded: false)
                },
                onCreateDays: { days in
                    dataManager.selectDate(days.lowerBound, scrollIfNeeded: false)
                    creationRequest = CreationRequest(days: days)
                },
                onEditItem: { item in
                    itemToEdit = item
                },
                onShowMore: { date in
                    popoverDay = date
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                scrollController.configureIfNeeded(initialMonth: dataManager.displayedMonth)
            }
            .onChange(of: dataManager.scrollRequestID) { _, _ in
                guard let targetWeek = dataManager.scrollTargetWeek else { return }
                scrollController.animateToWeek(targetWeek) { midMonth in
                    dataManager.syncDisplayedMonthFromScroll(midMonth)
                }
            }
        }
        .background(Theme.calendarCanvasBackground)
        .sheet(item: $itemToEdit) { item in
            ItemEditSheet(item: item, defaultDate: item.startDate ?? dataManager.selectedDate)
        }
        .sheet(item: $creationRequest) { request in
            ItemEditSheet(item: nil, defaultDate: request.days.lowerBound, defaultLastDay: request.days.upperBound)
        }
        .popover(isPresented: Binding(
            get: { popoverDay != nil },
            set: { if !$0 { popoverDay = nil } }
        )) {
            if let day = popoverDay {
                DayOverflowPopoverView(
                    date: day,
                    onEditItem: { item in
                        popoverDay = nil
                        itemToEdit = item
                    }
                )
            }
        }
    }

    private var weekdayHeaderRow: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { idx in
                let isWeekend = idx >= 5
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Text(weekDaySymbols[idx])
                        .font(.system(size: 11.5, weight: isWeekend ? .semibold : .medium, design: .rounded))
                        .foregroundColor(isWeekend ? Theme.weekendHeaderText : .primary.opacity(0.72))
                        .padding(.trailing, 8)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6.5)
                .background(isWeekend ? Theme.weekendHeaderBackground : Color.clear)
                .overlay(alignment: .trailing) {
                    if idx == 4 {
                        Rectangle()
                            .fill(Theme.weekdayDividerColor)
                            .frame(width: 0.75)
                    }
                }
            }
        }
        .background(Theme.calendarCanvasBackground)
    }
}

// MARK: - AppKit 硬裁剪视口容器 (严格隔离绘制、点击、悬停、拖放与滚轮边界，绝不遮挡顶栏)

private struct ClippedCalendarViewport: NSViewRepresentable {
    let dataManager: CalendarDataManager
    let scrollController: CalendarScrollController
    let onSelectDate: (Date) -> Void
    let onCreateDays: (ClosedRange<Date>) -> Void
    let onEditItem: (UnifiedItem) -> Void
    let onShowMore: (Date) -> Void

    private func makeRootView() -> CalendarWeeksCanvasView {
        CalendarWeeksCanvasView(
            dataManager: dataManager,
            scrollController: scrollController,
            onSelectDate: onSelectDate,
            onCreateDays: onCreateDays,
            onEditItem: onEditItem,
            onShowMore: onShowMore
        )
    }

    func makeNSView(context: Context) -> ClippingCalendarContainerNSView {
        let container = ClippingCalendarContainerNSView(rootView: makeRootView())
        container.onScrollWheel = { event in
            scrollController.handleScrollWheel(event) { midMonth in
                dataManager.syncDisplayedMonthFromScroll(midMonth)
            }
        }
        return container
    }

    func updateNSView(_ nsView: ClippingCalendarContainerNSView, context: Context) {
        nsView.onScrollWheel = { event in
            scrollController.handleScrollWheel(event) { midMonth in
                dataManager.syncDisplayedMonthFromScroll(midMonth)
            }
        }
        nsView.updateRootView(makeRootView())
    }

    static func dismantleNSView(_ nsView: ClippingCalendarContainerNSView, coordinator: ()) {
        nsView.tearDownMonitor()
    }
}

private final class ClippingCalendarContainerNSView: NSView {
    var onScrollWheel: ((NSEvent) -> Void)?
    private let hostingView: NSHostingView<CalendarWeeksCanvasView>
    nonisolated(unsafe) private var eventMonitor: Any?

    init(rootView: CalendarWeeksCanvasView) {
        self.hostingView = NSHostingView(rootView: rootView)
        super.init(frame: .zero)

        wantsLayer = true
        clipsToBounds = true
        layer?.masksToBounds = true

        hostingView.sizingOptions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateRootView(_ rootView: CalendarWeeksCanvasView) {
        hostingView.rootView = rootView
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // 严格限定命中测试在视口矩形内，防止顶部半截滚出周行拦截顶栏或星期栏的点击
        let localPoint = convert(point, from: superview)
        guard bounds.contains(localPoint) else { return nil }
        return super.hitTest(point)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            installMonitorIfNeeded()
        } else {
            tearDownMonitor()
        }
    }

    private func installMonitorIfNeeded() {
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self,
                  let window = self.window,
                  !self.isHiddenOrHasHiddenAncestor,
                  event.window === window,
                  window.attachedSheet == nil else {
                return event
            }

            let localPoint = self.convert(event.locationInWindow, from: nil)
            guard self.bounds.contains(localPoint) else {
                return event
            }

            let dy = abs(event.scrollingDeltaY)
            let dx = abs(event.scrollingDeltaX)
            guard dy > 0 && dy >= dx * 0.7 else {
                return event
            }

            self.onScrollWheel?(event)
            return nil
        }
    }

    func tearDownMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    deinit {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

// MARK: - 虚拟周流内部画布（独立订阅 scrollController，滚动时零触发外层重绘）

private struct CalendarWeeksCanvasView: View {
    @State private var preview: ResizePreview?
    @GestureState private var dragDays: ClosedRange<Date>? = nil
    let dataManager: CalendarDataManager
    let scrollController: CalendarScrollController
    let onSelectDate: (Date) -> Void
    let onCreateDays: (ClosedRange<Date>) -> Void
    let onEditItem: (UnifiedItem) -> Void
    let onShowMore: (Date) -> Void

    var body: some View {
        let _ = dataManager.weekDataRevision
        let selectedDayKey = dataManager.selectedDate
        let displayedMonthInt = DateUtils.yearMonthInt(for: dataManager.displayedMonth)

        GeometryReader { proxy in
            let viewportWidth = max(proxy.size.width, 1)
            let viewportHeight = max(proxy.size.height, 1)
            let visibleRows = viewportHeight >= 860 ? 6 : 5
            let rowHeight = max(108, viewportHeight / CGFloat(visibleRows))
            let colWidth = viewportWidth / 7.0

            let _ = scrollController.updateViewportMetrics(rowHeight: rowHeight, visibleRows: Double(visibleRows))
            let offsetWeeks = scrollController.offsetWeeks
            let firstWeekIdx = Int(floor(offsetWeeks))
            let endWeekIdx = firstWeekIdx + visibleRows + 1
            let renderRange = firstWeekIdx...endWeekIdx

            ZStack(alignment: .topLeading) {
                Theme.calendarCanvasBackground

                ForEach(renderRange, id: \.self) { weekIdx in
                    let weekStart = scrollController.weekStart(forIndex: weekIdx)
                    let weekSnapshot = dataManager.weekSnapshot(for: weekStart)
                    let selectedCol = weekSnapshot.days.firstIndex(where: { $0.dayKey == selectedDayKey })
                    let yPosition = CGFloat(Double(weekIdx) - offsetWeeks) * rowHeight

                    MonthWeekRowView(
                        weekSnapshot: weekSnapshot,
                        displayedMonthInt: displayedMonthInt,
                        selectedCol: selectedCol,
                        dragDays: $dragDays,
                        preview: $preview,
                        rowHeight: rowHeight,
                        colWidth: colWidth,
                        onSelectDate: onSelectDate,
                        onCreateDays: onCreateDays,
                        onEditItem: onEditItem,
                        onShowMore: onShowMore
                    )
                    .frame(width: viewportWidth, height: rowHeight)
                    .offset(y: yPosition)
                }
            }
            .frame(width: viewportWidth, height: viewportHeight, alignment: .topLeading)
            .clipped()
            .overlay(alignment: .top) {
                if let preview {
                    Text(preview.label)
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .shadow(radius: 3, y: 1)
                        .padding(.top, 5)
                        .allowsHitTesting(false)
                }
            }
        }
        .environment(dataManager)
    }
}

// MARK: - 连续周流滚动控制器（触控板原生 120Hz 惯性 + 鼠标滚轮指数阻尼 + 按钮丝滑滑行）

@MainActor
@Observable
final class CalendarScrollController {
    var offsetWeeks: Double = 0.0

    @ObservationIgnored private var anchorWeekStart: Date = DateUtils.firstWeekStartOfMonth(for: Date())
    @ObservationIgnored private var hasConfigured: Bool = false
    @ObservationIgnored private var lastSyncedYM: Int = 0
    @ObservationIgnored private var currentRowHeight: Double = 128.0
    @ObservationIgnored private var currentVisibleRows: Double = 5.0
    @ObservationIgnored nonisolated(unsafe) private var activeTimer: Timer?
    @ObservationIgnored private var onDominantMonthChanged: (@MainActor (Date) -> Void)?

    // 刻度鼠标滚轮平滑阻尼状态
    @ObservationIgnored private var wheelTargetWeeks: Double?
    // 显式按钮导航滑行状态
    @ObservationIgnored private var glideStartWeeks: Double = 0.0
    @ObservationIgnored private var glideTargetWeeks: Double = 0.0
    @ObservationIgnored private var glideStartTime: CFTimeInterval = 0.0
    @ObservationIgnored private var glideDuration: CFTimeInterval = 0.26
    @ObservationIgnored private var isGlidingToTarget: Bool = false

    func configureIfNeeded(initialMonth: Date) {
        guard !hasConfigured else { return }
        hasConfigured = true
        anchorWeekStart = DateUtils.firstWeekStartOfMonth(for: initialMonth)
        offsetWeeks = 0.0
        lastSyncedYM = DateUtils.yearMonthInt(for: initialMonth)
    }

    func updateViewportMetrics(rowHeight: CGFloat, visibleRows: Double) {
        currentRowHeight = max(Double(rowHeight), 80.0)
        currentVisibleRows = max(visibleRows, 1.0)
    }

    func weekStart(forIndex index: Int) -> Date {
        DateUtils.addWeeks(index, to: anchorWeekStart)
    }

    func handleScrollWheel(
        _ event: NSEvent,
        onDominantMonthChanged: @escaping @MainActor (Date) -> Void
    ) {
        self.onDominantMonthChanged = onDominantMonthChanged
        let safeRowHeight = max(currentRowHeight, 80.0)

        if event.hasPreciseScrollingDeltas {
            // 触控板 / Magic Mouse：1:1 透传 macOS 原生手势与系统级惯性曲线
            stopActiveMotion()
            let deltaWeeks = Double(event.scrollingDeltaY) / safeRowHeight
            offsetWeeks -= deltaWeeks
            syncDominantMonthIfNeeded()
        } else {
            // 传统刻度鼠标滚轮：累积目标位置 + 120Hz 指数平滑阻尼
            if isGlidingToTarget {
                stopActiveMotion()
            }
            let baseTarget = wheelTargetWeeks ?? offsetWeeks
            let stepWeeks = Double(event.scrollingDeltaY) * 0.45
            let nextTarget = baseTarget - stepWeeks
            let maxLead = 18.0
            wheelTargetWeeks = max(offsetWeeks - maxLead, min(offsetWeeks + maxLead, nextTarget))
            startWheelSmoothingTimer()
        }
    }

    func animateToWeek(
        _ targetWeek: Date,
        onDominantMonthChanged: @escaping @MainActor (Date) -> Void
    ) {
        self.onDominantMonthChanged = onDominantMonthChanged
        let targetMonday = DateUtils.startOfWeek(for: targetWeek)
        let targetIndex = Double(DateUtils.weeksBetween(from: anchorWeekStart, to: targetMonday))
        stopActiveMotion()

        let distance = abs(targetIndex - offsetWeeks)
        if distance < 0.005 {
            offsetWeeks = targetIndex
            return
        }

        // 跨度极大（例如从全局搜索跳跨多年前后）时先近距离衔接，再做优雅收尾滑行
        if distance > 48.0 {
            let direction = targetIndex > offsetWeeks ? 1.0 : -1.0
            offsetWeeks = targetIndex - direction * 6.0
        }

        isGlidingToTarget = true
        glideStartWeeks = offsetWeeks
        glideTargetWeeks = targetIndex
        glideStartTime = CACurrentMediaTime()
        glideDuration = min(0.32, max(0.20, 0.20 + min(distance, 12.0) * 0.01))

        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isGlidingToTarget else { return }
                let elapsed = CACurrentMediaTime() - self.glideStartTime
                let progress = min(1.0, max(0.0, elapsed / self.glideDuration))
                // Apple 风格三次缓出曲线：起步响应迅捷、落点柔顺无过冲
                let eased = 1.0 - pow(1.0 - progress, 3.0)
                self.offsetWeeks = self.glideStartWeeks + (self.glideTargetWeeks - self.glideStartWeeks) * eased

                if progress >= 1.0 {
                    self.offsetWeeks = self.glideTargetWeeks
                    self.stopActiveMotion()
                    self.syncDominantMonthIfNeeded()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        activeTimer = timer
    }

    private func startWheelSmoothingTimer() {
        guard activeTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let target = self.wheelTargetWeeks else {
                    self?.stopActiveMotion()
                    return
                }
                let diff = target - self.offsetWeeks
                if abs(diff) < 0.0015 {
                    self.offsetWeeks = target
                    self.stopActiveMotion()
                } else {
                    self.offsetWeeks += diff * 0.20
                }
                self.syncDominantMonthIfNeeded()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        activeTimer = timer
    }

    private func syncDominantMonthIfNeeded() {
        // 以视口中上部偏中行（约 42% 高度）的周四作为焦点月判定基准，与 Apple Calendar 视觉一致
        let midWeekIndex = Int(floor(offsetWeeks + currentVisibleRows * 0.42))
        let midWeekStart = weekStart(forIndex: midWeekIndex)
        let thursday = DateUtils.addDays(3, to: midWeekStart)
        let ym = DateUtils.yearMonthInt(for: thursday)
        if ym != lastSyncedYM {
            lastSyncedYM = ym
            onDominantMonthChanged?(DateUtils.startOfMonth(for: thursday))
        }
    }

    private func stopActiveMotion() {
        activeTimer?.invalidate()
        activeTimer = nil
        wheelTargetWeeks = nil
        isGlidingToTarget = false
    }

    deinit {
        activeTimer?.invalidate()
    }
}

// MARK: - 单周行视图 (纯几何布局，0 日期/轨道计算)

private struct MonthWeekRowView: View {
    let weekSnapshot: MonthWeekSnapshot
    let displayedMonthInt: Int
    let selectedCol: Int?
    let dragDays: GestureState<ClosedRange<Date>?>
    @Binding var preview: ResizePreview?
    let rowHeight: CGFloat
    let colWidth: CGFloat
    let onSelectDate: (Date) -> Void
    let onCreateDays: (ClosedRange<Date>) -> Void
    let onEditItem: (UnifiedItem) -> Void
    let onShowMore: (Date) -> Void

    private let headerHeight: CGFloat = 26
    private let trackHeight: CGFloat = 19

    // 仅日期格背景响应拖选，保留上层已有事项的拖放行为。
    private func dayDrag(from day: Date, column: Int) -> some Gesture {
        func range(at point: CGPoint) -> ClosedRange<Date> {
            MonthDaySelection.range(from: day, column: column, location: point,
                                    cellSize: CGSize(width: colWidth, height: rowHeight))
        }
        return DragGesture(minimumDistance: 5)
            .updating(dragDays) { value, selection, _ in
                selection = range(at: value.location)
            }
            .onEnded { value in
                let days = range(at: value.location)
                if days.lowerBound != days.upperBound { onCreateDays(days) }
            }
    }

    private var maxVisibleTracks: Int {
        let available = max(0, rowHeight - headerHeight)
        return max(1, Int(available / trackHeight))
    }

    var body: some View {
        let maxTracks = maxVisibleTracks
        let moreCounts = weekSnapshot.moreCounts(maxVisibleTracks: maxTracks)
        let days = weekSnapshot.days

        ZStack(alignment: .topLeading) {
            // 1. 底层 7 列单元格背景、阶梯跨月边界与预计算日期/农历
            HStack(spacing: 0) {
                ForEach(0..<days.count, id: \.self) { colIdx in
                    let meta = days[colIdx]
                    let isTopMonthBoundary = isDayWithinFirstWeekOfMonth(meta.date)
                    let isLeftMonthBoundary = meta.isFirstDayOfMonth && colIdx > 0

                    MonthGridCellBackground(
                        meta: meta,
                        isCurrentMonth: meta.yearMonthInt == displayedMonthInt,
                        isSelected: (preview?.days ?? dragDays.wrappedValue)?.contains(meta.dayKey) ?? (selectedCol == colIdx),
                        isRightmost: colIdx == 6,
                        isWorkdayEnd: colIdx == 4,
                        isTopMonthBoundary: isTopMonthBoundary,
                        isLeftMonthBoundary: isLeftMonthBoundary,
                        onSelect: { onSelectDate(meta.date) },
                        onDoubleClick: { onCreateDays(meta.dayKey...meta.dayKey) }
                    )
                    .frame(width: colWidth, height: rowHeight)
                    .simultaneousGesture(dayDrag(from: meta.dayKey, column: colIdx))
                }
            }

            // 2. 上层通栏跨天日程与待办事项排列层（纯坐标乘法）
            ForEach(weekSnapshot.items) { layoutItem in
                let isOverflow = (moreCounts[layoutItem.startCol] ?? 0) > 0 && layoutItem.trackIndex >= (maxTracks - 1)

                if !isOverflow && layoutItem.trackIndex < maxTracks {
                    let xOffset = CGFloat(layoutItem.startCol) * colWidth + 2
                    let yOffset = headerHeight + CGFloat(layoutItem.trackIndex) * trackHeight
                    let bannerWidth = CGFloat(layoutItem.span) * colWidth - 4

                    WeekItemView(
                        layoutItem: layoutItem,
                        width: bannerWidth,
                        weekStart: weekSnapshot.weekStartDate,
                        cellSize: CGSize(width: colWidth, height: rowHeight),
                        trackY: yOffset,
                        preview: $preview,
                        onEdit: { onEditItem(layoutItem.item) }
                    )
                    .offset(x: xOffset, y: yOffset)
                }
            }

            // 3. 各列 "+N 更多…" 溢出按钮
            ForEach(Array(moreCounts.keys), id: \.self) { colIdx in
                if let count = moreCounts[colIdx], count > 0, colIdx < days.count {
                    let xOffset = CGFloat(colIdx) * colWidth + 4
                    let yOffset = headerHeight + CGFloat(maxTracks - 1) * trackHeight
                    let date = days[colIdx].date

                    Button(action: {
                        onShowMore(date)
                    }) {
                        Text("+\(count) 更多…")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Theme.innerBackground.opacity(0.85))
                            .cornerRadius(3)
                    }
                    .buttonStyle(.plain)
                    .offset(x: xOffset, y: yOffset)
                }
            }
        }
    }

    private func isDayWithinFirstWeekOfMonth(_ date: Date) -> Bool {
        DateUtils.calendar.component(.day, from: date) <= 7
    }
}

private struct ResizePreview {
    let id: String
    let endpoint: MonthDaySelection.Endpoint
    let days: ClosedRange<Date>?

    var label: String {
        guard let days else { return "无效日期范围，松开取消" }
        let date = endpoint == .start ? days.lowerBound : days.upperBound
        let title = endpoint == .start ? "开始" : "结束（含当天）"
        return title + "  " + date.formatted(.dateTime.year().month().day().weekday())
    }
}

// 原生手柄捕获从按下到松开的鼠标序列，离开手柄后继续跟踪。
private struct ResizeGrip: NSViewRepresentable {
    let label: String
    let color: NSColor
    let change: (CGPoint?, Bool) -> Void

    func makeNSView(context: Context) -> GripView { GripView() }

    func updateNSView(_ view: GripView, context: Context) {
        view.toolTip = label
        view.setAccessibilityLabel(label)
        view.color = color
        view.change = change
    }

    final class GripView: NSView {
        var change: ((CGPoint?, Bool) -> Void)?
        var color = NSColor.white
        private var active = false
        private var hovered = false
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override func resetCursorRects() {
            addCursorRect(visibleRect, cursor: .resizeLeftRight)
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect,
                .mouseEnteredAndExited, .cursorUpdate], owner: self))
        }

        override func cursorUpdate(with event: NSEvent) { NSCursor.resizeLeftRight.set() }
        override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
        override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

        override func draw(_ dirtyRect: NSRect) {
            let emphasized = active || hovered
            if emphasized {
                NSColor.black.withAlphaComponent(0.25).setFill()
                NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3).fill()
            }
            color.withAlphaComponent(emphasized ? 1 : 0.75).setFill()
            let bar = bounds.insetBy(dx: emphasized ? 5 : 6, dy: emphasized ? 1.5 : 3)
            NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).fill()
        }

        private func report(_ event: NSEvent, finished: Bool) {
            // 横坐标从七列共同的视口左边缘量起，避免按手柄宽度或横幅起点偏移。
            var parent = superview
            while let view = parent, !(view is ClippingCalendarContainerNSView) { parent = view.superview }
            guard let parent else { change?(nil, true); return }
            let location = event.locationInWindow
            let viewportPoint = parent.convert(location, from: nil)
            guard parent.bounds.contains(viewportPoint) else { change?(nil, true); return }
            let x = viewportPoint.x
            let y = convert(location, from: nil).y
            change?(CGPoint(x: x, y: y), finished)
        }

        override func mouseDown(with event: NSEvent) {
            active = true
            needsDisplay = true
            NSCursor.resizeLeftRight.set()
            report(event, finished: false)
        }

        override func mouseDragged(with event: NSEvent) {
            guard active else { return }
            NSCursor.resizeLeftRight.set()
            report(event, finished: false)
        }

        override func mouseUp(with event: NSEvent) {
            guard active else { return }
            active = false
            needsDisplay = true
            report(event, finished: true)
            if !bounds.contains(convert(event.locationInWindow, from: nil)) { NSCursor.arrow.set() }
            window?.invalidateCursorRects(for: self)
        }
    }
}

// MARK: - 单项事项/通栏横幅渲染 (WeekItemView)

private struct WeekItemView: View {
    let layoutItem: MonthWeekLayoutItem
    let width: CGFloat
    let weekStart: Date
    let cellSize: CGSize
    let trackY: CGFloat
    @Binding var preview: ResizePreview?
    let onEdit: () -> Void
    @State private var resizeFailed = false

    @Environment(CalendarDataManager.self) private var dataManager

    private var item: UnifiedItem { layoutItem.item }

    private var bannerTextColor: Color {
        item.isLightColor ? Color.black.opacity(0.85) : .white
    }

    private var canResize: Bool {
        layoutItem.isSpanningBanner && item.type == .event && item.startDate != nil && item.endDate != nil &&
        (layoutItem.span > 1 || layoutItem.isContinuesFromPrevWeek || layoutItem.isContinuesToNextWeek) &&
        dataManager.allCalendars.contains { $0.calendarIdentifier == item.listID && $0.allowsContentModifications }
    }

    private func handle(_ endpoint: MonthDaySelection.Endpoint) -> some View {
        let label = endpoint == .start ? "拖动调整开始日期" : "拖动调整结束日期（含当天）"
        return ResizeGrip(label: label, color: NSColor(bannerTextColor)) { point, finished in
            guard let point else {
                preview = nil
                return
            }
            let day = MonthDaySelection.targetDay(from: weekStart, column: 0,
                location: CGPoint(x: point.x, y: trackY + point.y), cellSize: cellSize)
            let dates = MonthDaySelection.resized(item, endpoint: endpoint, to: day)
            if finished {
                preview = nil
                guard let dates, dates.start != item.startDate || dates.end != item.endDate else { return }
                resizeFailed = !dataManager.resizeEvent(item, interval: dates)
            } else if let dates {
                let first = DateUtils.startOfDay(for: dates.start)
                let last = endpoint == .end ? day : (item.isAllDay
                    ? MonthDaySelection.lastDay(start: first, end: dates.end)
                    : DateUtils.startOfDay(for: dates.end))
                preview = ResizePreview(id: item.id, endpoint: endpoint, days: first...last)
            } else {
                preview = ResizePreview(id: item.id, endpoint: endpoint, days: nil)
            }
        }
        .frame(width: 14, height: 16.5)
    }

    @ViewBuilder private var content: some View {
        Group {
            if layoutItem.isSpanningBanner {
                HStack(spacing: 4) {
                    if let iconName = layoutItem.bannerIconName {
                        Image(systemName: iconName)
                            .font(.system(size: 8))
                    }

                    Text(item.title)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 0)

                    if layoutItem.isContinuesToNextWeek {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 7.5, weight: .bold))
                            .opacity(0.7)
                    }
                }
                .padding(.horizontal, 4)
                .foregroundColor(bannerTextColor)
            } else if item.type == .reminder {
                HStack(spacing: 4) {
                    Button(action: {
                        withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                            dataManager.toggleReminderCompletion(item)
                        }
                    }) {
                        ZStack {
                            if item.isCompleted {
                                Circle()
                                    .fill(item.listColor)
                                    .frame(width: 7.5, height: 7.5)
                            } else {
                                Circle()
                                    .strokeBorder(item.listColor, lineWidth: 1.3)
                                    .frame(width: 7.5, height: 7.5)
                            }
                        }
                        .frame(width: 10, height: 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(item.isCompleted ? "标记为未完成" : "标记为已完成")

                    Text(item.title)
                        .font(.system(size: 10.5, weight: .regular))
                        .strikethrough(item.isCompleted)
                        .foregroundColor(item.isCompleted ? .secondary.opacity(0.55) : .primary.opacity(0.9))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 0)

                    if let time = item.timeText {
                        Text(time)
                            .font(.system(size: 9, weight: .regular, design: .monospaced))
                            .foregroundColor(.secondary.opacity(0.75))
                    }
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 1)
            } else {
                HStack(spacing: 3.5) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(item.listColor)
                        .frame(width: 2.5, height: 10)

                    Text(item.title)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundColor(.primary.opacity(0.9))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 0)

                    if let time = item.timeText {
                        Text(time)
                            .font(.system(size: 9, weight: .regular, design: .monospaced))
                            .foregroundColor(.secondary.opacity(0.75))
                    }
                }
                .padding(.horizontal, 2.5)
                .padding(.vertical, 1)
            }
        }
    }

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: layoutItem.isContinuesFromPrevWeek ? 0 : 3.5,
            bottomLeadingRadius: layoutItem.isContinuesFromPrevWeek ? 0 : 3.5,
            bottomTrailingRadius: layoutItem.isContinuesToNextWeek ? 0 : 3.5,
            topTrailingRadius: layoutItem.isContinuesToNextWeek ? 0 : 3.5
        )
        // 三个互不重叠的命中区域，只有中间区域能启动系统拖放。
        HStack(spacing: 0) {
            if canResize && !layoutItem.isContinuesFromPrevWeek { handle(.start) }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2, perform: onEdit)
                .draggable(item.id)
            if canResize && !layoutItem.isContinuesToNextWeek { handle(.end) }
        }
        .frame(width: width, height: 16.5)
        .background {
            if layoutItem.isSpanningBanner { shape.fill(item.listColor) }
        }
        .overlay {
            if preview?.id == item.id {
                shape.strokeBorder(Color.primary.opacity(0.8), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .contextMenu {
            Button(action: onEdit) {
                Label("编辑详情", systemImage: "pencil")
            }

            if item.type == .reminder {
                Button(action: {
                    dataManager.toggleReminderCompletion(item)
                }) {
                    Label(item.isCompleted ? "标记为未完成" : "标记为已完成", systemImage: item.isCompleted ? "circle" : "checkmark.circle")
                }
            }

            Button(action: {
                dataManager.unscheduleToBacklog(byID: item.id)
            }) {
                Label("移入待办池 (清除截止日期)", systemImage: "tray.and.arrow.down")
            }

            Divider()

            Button(role: .destructive, action: {
                dataManager.deleteItem(item)
            }) {
                Label("删除", systemImage: "trash")
            }
        }
        .alert("未能调整日程日期", isPresented: $resizeFailed) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请检查日历写入权限或刷新后重试。")
        }
    }
}

// MARK: - 单日网格背景、阶梯跨月边界与预计算日期数字 (MonthGridCellBackground)

private struct MonthGridCellBackground: View {
    let meta: MonthDayCellMeta
    let isCurrentMonth: Bool
    let isSelected: Bool
    let isRightmost: Bool
    let isWorkdayEnd: Bool
    let isTopMonthBoundary: Bool
    let isLeftMonthBoundary: Bool
    let onSelect: () -> Void
    let onDoubleClick: () -> Void

    @Environment(CalendarDataManager.self) private var dataManager
    @State private var isHovered: Bool = false
    @State private var isDropTargeted: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(meta.lunarString)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(isCurrentMonth ? .secondary.opacity(0.65) : .secondary.opacity(0.32))
                    .lineLimit(1)

                Spacer()

                if meta.isToday {
                    Text(meta.dayNumberString)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.rose)
                        .clipShape(Capsule())
                } else {
                    Text(meta.dayNumberString)
                        .font(.system(
                            size: 12,
                            weight: (isSelected || meta.isFirstDayOfMonth) ? .semibold : .medium,
                            design: .rounded
                        ))
                        .foregroundColor(dayNumberColor)
                }
            }
            .padding(.horizontal, 7)
            .padding(.top, 5)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cellBackgroundColor)
        .overlay(hairlineBorders)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onDoubleClick()
        }
        .onTapGesture(count: 1) {
            onSelect()
        }
        .onHover { isHovered = $0 }
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let id = droppedIDs.first else { return false }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                dataManager.scheduleItem(byID: id, to: meta.date)
            }
            return true
        } isTargeted: { targeted in
            withAnimation(.easeInOut(duration: 0.15)) {
                isDropTargeted = targeted
            }
        }
    }

    private var dayNumberColor: Color {
        if !isCurrentMonth {
            return meta.isFirstDayOfMonth ? .secondary.opacity(0.62) : .secondary.opacity(0.36)
        }
        return meta.isWeekend ? .secondary.opacity(0.84) : .primary.opacity(0.92)
    }

    private var cellBackgroundColor: Color {
        if isDropTargeted {
            return Theme.accent.opacity(0.14)
        }
        if isSelected {
            return Theme.accent.opacity(0.14)
        }
        if isHovered {
            return Theme.hoverHighlight
        }
        // 所有常规日期格保持纯净透明（透出统一画布底色），彻底杜绝跨月滚动时的 RGBA 插值闪灰
        return Color.clear
    }

    @ViewBuilder
    private var hairlineBorders: some View {
        ZStack {
            if !isRightmost {
                HStack {
                    Spacer()
                    Rectangle()
                        .fill(isWorkdayEnd ? Theme.weekdayDividerColor : Theme.gridBorderColor)
                        .frame(width: isWorkdayEnd ? 0.75 : 0.5)
                }
            }
            VStack {
                Spacer()
                Rectangle()
                    .fill(Theme.gridBorderColor)
                    .frame(height: 0.5)
            }
            // Apple Calendar 阶梯跨月边界：当月 1~7 日顶边与 1 日左侧清晰区隔相邻月份
            if isTopMonthBoundary {
                VStack {
                    Rectangle()
                        .fill(Theme.monthBoundaryColor)
                        .frame(height: 0.8)
                    Spacer()
                }
            }
            if isLeftMonthBoundary {
                HStack {
                    Rectangle()
                        .fill(Theme.monthBoundaryColor)
                        .frame(width: 0.8)
                    Spacer()
                }
            }
            if isSelected {
                Rectangle()
                    .stroke(Theme.accent.opacity(0.42), lineWidth: 1)
            } else if isDropTargeted {
                Rectangle()
                    .stroke(Theme.accent, lineWidth: 1.5)
            }
        }
    }
}

// MARK: - 超出事项弹出框 (DayOverflowPopoverView)

private struct DayOverflowPopoverView: View {
    let date: Date
    let onEditItem: (UnifiedItem) -> Void
    @Environment(CalendarDataManager.self) private var dataManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(DateUtils.formatDayHeader(date))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Spacer()
                Text(DateUtils.lunarDayString(for: date))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .padding(.bottom, 2)

            Divider()

            ScrollView {
                VStack(spacing: 4) {
                    let items = dataManager.monthItems(for: date)
                    ForEach(items) { item in
                        ItemRowView(item: item, isCompact: true)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: 280)
        }
        .padding(12)
        .frame(width: 280)
    }
}
