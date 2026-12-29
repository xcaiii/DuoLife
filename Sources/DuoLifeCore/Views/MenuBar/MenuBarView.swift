import SwiftUI
import AppKit

public struct MenuBarView: View {
    @Environment(CalendarDataManager.self) private var dataManager
    @Environment(\.openWindow) private var openWindow
    @State private var quickTitle: String = ""
    @State private var isEvent: Bool = false

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            // 顶栏：迷你月历与月份切换
            VStack(spacing: 6) {
                HStack {
                    Text(DateUtils.formatMonthHeader(dataManager.displayedMonth))
                        .font(.system(size: 13, weight: .bold))

                    Spacer()

                    // 模式快捷切换
                    HStack(spacing: 2) {
                        ForEach(AppMode.allCases) { mode in
                            let isSelected = dataManager.currentMode == mode
                            Button(action: {
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) {
                                    dataManager.switchMode(to: mode)
                                }
                            }) {
                                HStack(spacing: 3) {
                                    Image(systemName: mode.icon)
                                        .font(.system(size: 8.5))
                                    Text(mode.shortTitle)
                                        .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                                }
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(isSelected ? mode.tintColor.opacity(0.18) : Color.clear)
                                .foregroundColor(isSelected ? mode.tintColor : .secondary)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(1.5)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(Capsule())

                    HStack(spacing: 2) {
                        Button(action: {
                            dataManager.navigateToMonth(DateUtils.addMonths(-1, to: dataManager.displayedMonth))
                        }) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10))
                                .padding(4)
                        }
                        .buttonStyle(.plain)

                        Button(action: {
                            let today = Date()
                            dataManager.navigateToMonth(today)
                            dataManager.selectDate(today)
                        }) {
                            Text("今")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.06))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)

                        Button(action: {
                            dataManager.navigateToMonth(DateUtils.addMonths(1, to: dataManager.displayedMonth))
                        }) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10))
                                .padding(4)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)

                // 迷你星期表头与日历网格
                MiniMonthCalendar()
                    .padding(.horizontal, 8)
            }

            Divider()
                .padding(.vertical, 4)

            // 中部：今日日程与待办
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    HStack(spacing: 4) {
                        Text(DateUtils.formatDayHeader(dataManager.selectedDate))
                            .font(.system(size: 12, weight: .semibold))

                        Text(dataManager.currentMode.shortTitle)
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(dataManager.currentMode.tintColor.opacity(0.16))
                            .foregroundColor(dataManager.currentMode.tintColor)
                            .clipShape(Capsule())
                    }
                    Spacer()
                    Text("\(dataManager.agendaItems.count) 项")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)

                if dataManager.agendaItems.isEmpty {
                    Text("今日暂无安排")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(dataManager.agendaItems) { item in
                                ItemRowView(item: item, isCompact: true)
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                    .frame(maxHeight: 180)
                }
            }

            Divider()
                .padding(.vertical, 4)

            // 快速新建输入栏
            HStack(spacing: 6) {
                Picker("", selection: $isEvent) {
                    Text("待办").tag(false)
                    Text("日程").tag(true)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(width: 60)

                TextField("快速添加...", text: $quickTitle)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .onSubmit {
                        submitQuickItem()
                    }

                Button(action: submitQuickItem) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
                .disabled(quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)

            Divider()

            // 底栏控制操作
            HStack {
                Button("打开完整窗口") {
                    openFullMainWindow()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundColor(.accentColor)

                Spacer()

                Button("退出") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.02))
        }
        .frame(width: 320)
        .onAppear {
            dataManager.checkCurrentAuthorization()
        }
    }

    private func submitQuickItem() {
        let text = quickTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let nlp = NaturalLanguageParser.shared.parse(text)
        let actualTitle = nlp.cleanTitle.isEmpty ? text : nlp.cleanTitle

        if isEvent || nlp.isEventSuggested {
            let start = nlp.parsedDate ?? Date()
            let end = start.addingTimeInterval(3600)
            dataManager.createEvent(title: actualTitle, startDate: start, endDate: end, isAllDay: !nlp.hasSpecificTime)
        } else {
            dataManager.createReminder(title: actualTitle, dueDate: nlp.parsedDate ?? dataManager.selectedDate, priority: nlp.priority)
        }
        quickTitle = ""
    }

    private func openFullMainWindow() {
        if let window = NSApplication.shared.windows.first(where: { $0.canBecomeMain }) {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
        } else {
            openWindow(id: "main-window")
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }
}

private struct MiniMonthCalendar: View {
    @Environment(CalendarDataManager.self) private var dataManager
    let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
    let weekDaySymbols = ["一", "二", "三", "四", "五", "六", "日"]

    var monthDates: [Date] {
        DateUtils.daysInMonthGrid(for: dataManager.displayedMonth)
    }

    var body: some View {
        VStack(spacing: 2) {
            // 星期标签
            HStack(spacing: 2) {
                ForEach(weekDaySymbols, id: \.self) { sym in
                    Text(sym)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            // 日期网格
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(monthDates, id: \.self) { date in
                    let isCurrentMonth = DateUtils.calendar.isDate(date, equalTo: dataManager.displayedMonth, toGranularity: .month)
                    let isToday = DateUtils.isToday(date)
                    let isSelected = DateUtils.isSameDay(date, dataManager.selectedDate)
                    let dayNum = "\(DateUtils.calendar.component(.day, from: date))"

                    Button(action: {
                        dataManager.selectDate(date)
                    }) {
                        Text(dayNum)
                            .font(.system(size: 10, weight: isToday ? .bold : (isSelected ? .semibold : .regular)))
                            .foregroundColor(isToday ? .white : (isCurrentMonth ? .primary : .secondary.opacity(0.35)))
                            .frame(maxWidth: .infinity, minHeight: 18)
                            .background(
                                isToday ? Circle().fill(Color.accentColor).frame(width: 17, height: 17) :
                                (isSelected ? Circle().fill(Color.accentColor.opacity(0.18)).frame(width: 17, height: 17) : nil)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
