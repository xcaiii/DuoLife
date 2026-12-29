import SwiftUI
import EventKit

public struct FilterSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CalendarDataManager.self) private var dataManager
    var onOpenLinearSettings: (() -> Void)?
    @State private var selectedMode: AppMode = .work
    @State private var selectedTab: Int = 0 // 0: 待办列表, 1: 日历列表

    public init(onOpenLinearSettings: (() -> Void)? = nil) {
        self.onOpenLinearSettings = onOpenLinearSettings
    }

    public var body: some View {
        VStack(spacing: 0) {
            // MARK: - 顶栏标题与关闭
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("模式与列表预设")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Text("为工作与生活定制两套专属筛选，随时随地一键切换")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button(action: { dismiss() }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            // MARK: - 工作模式 vs 生活模式 顶层大分段切换器
            HStack(spacing: 4) {
                ForEach(AppMode.allCases) { mode in
                    let isCurrentConfiguring = selectedMode == mode
                    Button(action: {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) {
                            selectedMode = mode
                            dataManager.switchMode(to: mode)
                        }
                    }) {
                        HStack(spacing: 5) {
                            Image(systemName: mode.icon)
                                .font(.system(size: 11, weight: isCurrentConfiguring ? .bold : .medium))

                            Text(mode.title)
                                .font(.system(size: 11.5, weight: isCurrentConfiguring ? .bold : .medium, design: .rounded))

                            if dataManager.currentMode == mode {
                                Text("当前")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(mode.tintColor.opacity(0.2))
                                    .foregroundColor(mode.tintColor)
                                    .clipShape(Capsule())
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            isCurrentConfiguring ?
                            Theme.cardBackground :
                            Color.clear
                        )
                        .foregroundColor(isCurrentConfiguring ? mode.tintColor : .secondary)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .shadow(color: isCurrentConfiguring ? Color.black.opacity(0.08) : Color.clear, radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2.5)
            .background(Color.primary.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            // MARK: - 模式说明小横条
            HStack(spacing: 6) {
                Circle()
                    .fill(selectedMode.tintColor)
                    .frame(width: 6, height: 6)

                Text(selectedMode.description)
                    .font(.system(size: 10, design: .rounded))
                    .foregroundColor(.secondary)

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            // MARK: - 自定义胶囊切换器 (待办列表 vs 日历)
            HStack(spacing: 4) {
                Button(action: {
                    withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                        selectedTab = 0
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "checklist")
                            .font(.system(size: 10))
                        Text("待办列表 (\(dataManager.allReminderLists.count))")
                            .font(.system(size: 11, weight: selectedTab == 0 ? .bold : .medium, design: .rounded))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(selectedTab == 0 ? Theme.cardBackground : Color.clear)
                    .foregroundColor(selectedTab == 0 ? .primary : .secondary)
                    .clipShape(Capsule())
                    .shadow(color: selectedTab == 0 ? Color.black.opacity(0.08) : Color.clear, radius: 2)
                }
                .buttonStyle(.plain)

                Button(action: {
                    withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                        selectedTab = 1
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                            .font(.system(size: 10))
                        Text("日历 (\(dataManager.allCalendars.count))")
                            .font(.system(size: 11, weight: selectedTab == 1 ? .bold : .medium, design: .rounded))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(selectedTab == 1 ? Theme.cardBackground : Color.clear)
                    .foregroundColor(selectedTab == 1 ? .primary : .secondary)
                    .clipShape(Capsule())
                    .shadow(color: selectedTab == 1 ? Color.black.opacity(0.08) : Color.clear, radius: 2)
                }
                .buttonStyle(.plain)

                Spacer()

                // 快捷操作：全选 / 全不选
                HStack(spacing: 4) {
                    Button(action: {
                        withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                            dataManager.setAllIncluded(isReminder: selectedTab == 0, includeAll: true, for: selectedMode)
                        }
                    }) {
                        Text("全选")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.04))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)

                    Button(action: {
                        withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                            dataManager.setAllIncluded(isReminder: selectedTab == 0, includeAll: false, for: selectedMode)
                        }
                    }) {
                        Text("全不选")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.04))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            Rectangle()
                .fill(Theme.innerBorder.opacity(0.6))
                .frame(height: 1)

            // MARK: - 默认新建目标提示与快捷选择器
            HStack(spacing: 8) {
                Image(systemName: "star.fill")
                    .font(.system(size: 10))
                    .foregroundColor(Theme.amber)

                Text(selectedTab == 0 ? "默认待办列表:" : "默认日历:")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(.secondary)

                if selectedTab == 0 {
                    Picker("", selection: Binding(
                        get: {
                            dataManager.defaultReminderListID(for: selectedMode) ?? (dataManager.currentDefaultReminderList?.calendarIdentifier ?? "")
                        },
                        set: { newID in
                            dataManager.setDefaultReminderList(id: newID, for: selectedMode)
                        }
                    )) {
                        ForEach(dataManager.allReminderLists, id: \.calendarIdentifier) { list in
                            Text(list.title).tag(list.calendarIdentifier)
                        }
                    }
                    .labelsHidden()
                } else {
                    Picker("", selection: Binding(
                        get: {
                            dataManager.defaultCalendarID(for: selectedMode) ?? (dataManager.currentDefaultCalendar?.calendarIdentifier ?? "")
                        },
                        set: { newID in
                            dataManager.setDefaultCalendar(id: newID, for: selectedMode)
                        }
                    )) {
                        ForEach(dataManager.allCalendars, id: \.calendarIdentifier) { cal in
                            Text(cal.title).tag(cal.calendarIdentifier)
                        }
                    }
                    .labelsHidden()
                }

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(Theme.innerBackground.opacity(0.5))

            Rectangle()
                .fill(Theme.innerBorder.opacity(0.4))
                .frame(height: 1)

            // MARK: - 列表条目卡片流
            ScrollView {
                LazyVStack(spacing: 6) {
                    if selectedTab == 0 {
                        // 提醒事项列表
                        if dataManager.allReminderLists.isEmpty {
                            emptyPlaceholder(text: "未发现提醒事项列表")
                        } else {
                            ForEach(Array(dataManager.allReminderLists.enumerated()), id: \.element.calendarIdentifier) { index, list in
                                let isExcluded = dataManager.isExcluded(id: list.calendarIdentifier, for: selectedMode)
                                let currentDefault = dataManager.defaultReminderListID(for: selectedMode)
                                let isDefault = (currentDefault == list.calendarIdentifier) ||
                                    (currentDefault == nil && dataManager.currentDefaultReminderList?.calendarIdentifier == list.calendarIdentifier)
                                filterItemRow(
                                    title: list.title,
                                    color: Color(cgColor: list.cgColor),
                                    isOn: !isExcluded,
                                    isDefault: isDefault,
                                    tintColor: selectedMode.tintColor,
                                    canReorder: true,
                                    canMoveUp: index > 0,
                                    canMoveDown: index < dataManager.allReminderLists.count - 1,
                                    moveUpAction: {
                                        withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
                                            dataManager.moveReminderList(fromIndex: index, toIndex: index - 1)
                                        }
                                    },
                                    moveDownAction: {
                                        withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
                                            dataManager.moveReminderList(fromIndex: index, toIndex: index + 1)
                                        }
                                    },
                                    toggleAction: {
                                        dataManager.toggleCalendarExclusion(id: list.calendarIdentifier, for: selectedMode)
                                    },
                                    setDefaultAction: {
                                        dataManager.setDefaultReminderList(id: list.calendarIdentifier, for: selectedMode)
                                    }
                                )
                            }
                        }
                    } else {
                        // 日历日程列表
                        if dataManager.allCalendars.isEmpty {
                            emptyPlaceholder(text: "未发现日历")
                        } else {
                            ForEach(dataManager.allCalendars, id: \.calendarIdentifier) { cal in
                                let isExcluded = dataManager.isExcluded(id: cal.calendarIdentifier, for: selectedMode)
                                let currentDefault = dataManager.defaultCalendarID(for: selectedMode)
                                let isDefault = (currentDefault == cal.calendarIdentifier) ||
                                    (currentDefault == nil && dataManager.currentDefaultCalendar?.calendarIdentifier == cal.calendarIdentifier)
                                filterItemRow(
                                    title: cal.title,
                                    color: Color(cgColor: cal.cgColor),
                                    isOn: !isExcluded,
                                    isDefault: isDefault,
                                    tintColor: selectedMode.tintColor,
                                    toggleAction: {
                                        dataManager.toggleCalendarExclusion(id: cal.calendarIdentifier, for: selectedMode)
                                    },
                                    setDefaultAction: {
                                        dataManager.setDefaultCalendar(id: cal.calendarIdentifier, for: selectedMode)
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(12)
            }

            Rectangle()
                .fill(Theme.innerBorder.opacity(0.6))
                .frame(height: 1)

            // MARK: - 底栏统计与完成
            HStack {
                let activeCount = selectedTab == 0
                    ? dataManager.allReminderLists.filter { !dataManager.isExcluded(id: $0.calendarIdentifier, for: selectedMode) }.count
                    : dataManager.allCalendars.filter { !dataManager.isExcluded(id: $0.calendarIdentifier, for: selectedMode) }.count
                let totalCount = selectedTab == 0 ? dataManager.allReminderLists.count : dataManager.allCalendars.count

                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    Text("当前预设已选 \(activeCount) / \(totalCount) 项 (已自动保存)")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if let onOpenLinearSettings {
                    Button(action: {
                        dismiss()
                        DispatchQueue.main.async {
                            onOpenLinearSettings()
                        }
                    }) {
                        HStack(spacing: 3) {
                            Image(systemName: "square.stack.3d.up")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("Linear 设置")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        }
                        .foregroundColor(Theme.purple)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(Theme.purple.opacity(0.1))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button("完成") {
                    dismiss()
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .padding(.horizontal, 14)
                .padding(.vertical, 4.5)
                .background(selectedMode.tintColor)
                .foregroundColor(.white)
                .clipShape(Capsule())
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.innerBackground.opacity(0.4))
        }
        .frame(width: 340, height: 460)
        .background(Theme.cardBackground)
        .onAppear {
            self.selectedMode = dataManager.currentMode
        }
    }

    @ViewBuilder
    private func filterItemRow(
        title: String,
        color: Color,
        isOn: Bool,
        isDefault: Bool,
        tintColor: Color,
        canReorder: Bool = false,
        canMoveUp: Bool = false,
        canMoveDown: Bool = false,
        moveUpAction: (() -> Void)? = nil,
        moveDownAction: (() -> Void)? = nil,
        toggleAction: @escaping () -> Void,
        setDefaultAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Button(action: {
                withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                    toggleAction()
                }
            }) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)

                    Text(title)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(isOn ? .primary : .secondary.opacity(0.6))
                        .strikethrough(!isOn)

                    Spacer()

                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(isOn ? tintColor : .secondary.opacity(0.3))
                }
            }
            .buttonStyle(.plain)

            // 设为默认按钮 / 默认徽标
            Button(action: {
                withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                    setDefaultAction()
                }
            }) {
                HStack(spacing: 2) {
                    if isDefault {
                        Image(systemName: "star.fill")
                            .font(.system(size: 8))
                        Text("默认")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    } else {
                        Text("设为默认")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(isDefault ? Theme.amber.opacity(0.18) : Color.primary.opacity(0.04))
                .foregroundColor(isDefault ? Theme.amber : .secondary.opacity(0.7))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(isDefault ? "当前默认新建目标" : "设为双击新建时的默认目标")

            if canReorder {
                HStack(spacing: 2) {
                    Button(action: { moveUpAction?() }) {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(canMoveUp ? .primary : .secondary.opacity(0.2))
                            .frame(width: 18, height: 18)
                            .background(Color.primary.opacity(canMoveUp ? 0.05 : 0.01))
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canMoveUp)
                    .help("向上调整清单顺序")

                    Button(action: { moveDownAction?() }) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(canMoveDown ? .primary : .secondary.opacity(0.2))
                            .frame(width: 18, height: 18)
                            .background(Color.primary.opacity(canMoveDown ? 0.05 : 0.01))
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canMoveDown)
                    .help("向下调整清单顺序")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(isOn ? Theme.innerBackground : Color.clear)
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isOn ? Theme.innerBorder : Color.clear, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func emptyPlaceholder(text: String) -> some View {
        VStack(spacing: 4) {
            Spacer()
            Text(text)
                .font(.system(size: 12, design: .rounded))
                .foregroundColor(.secondary)
            Spacer()
        }
        .frame(height: 120)
    }
}
