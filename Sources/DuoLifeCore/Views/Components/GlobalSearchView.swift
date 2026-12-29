import SwiftUI

public enum SearchCategory: String, CaseIterable, Identifiable {
    case all = "全部"
    case backlog = "待办池"
    case agenda = "日程规划"
    case completed = "已完成"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .backlog: return "tray.fill"
        case .agenda: return "calendar"
        case .completed: return "checkmark.circle.fill"
        }
    }
}

public struct GlobalSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CalendarDataManager.self) private var dataManager

    @State private var searchText: String = ""
    @State private var selectedCategory: SearchCategory = .all
    @State private var rawSearchResults: [UnifiedItem] = []
    @State private var isSearching: Bool = false
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var isSearchFocused: Bool

    public let onJumpToDate: ((Date) -> Void)?

    public init(onJumpToDate: ((Date) -> Void)? = nil) {
        self.onJumpToDate = onJumpToDate
    }

    private var filteredResults: [UnifiedItem] {
        switch selectedCategory {
        case .all:
            return rawSearchResults
        case .backlog:
            return rawSearchResults.filter { $0.isUndated && !$0.isCompleted }
        case .agenda:
            return rawSearchResults.filter { ($0.type == .event || $0.startDate != nil) && !$0.isCompleted }
        case .completed:
            return rawSearchResults.filter { $0.isCompleted }
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            // MARK: - 顶栏搜索输入区 (高对比度原生质感)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.accent)

                TextField("全局全量搜索待办、日程、已完成或备注... (⌘F)", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .medium))
                    .focused($isSearchFocused)

                if isSearching {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.trailing, 2)
                }

                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Button("ESC") {
                    dismiss()
                }
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Color.primary.opacity(0.06))
                .foregroundColor(.secondary)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Theme.innerBackground)

            Rectangle()
                .fill(Theme.innerBorder)
                .frame(height: 1)

            // MARK: - 分类过滤药丸栏
            HStack(spacing: 6) {
                ForEach(SearchCategory.allCases) { cat in
                    let isSelected = selectedCategory == cat
                    Button(action: {
                        withAnimation(.spring(response: 0.2, dampingFraction: 0.75)) {
                            selectedCategory = cat
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: cat.icon)
                                .font(.system(size: 9.5))
                            Text(cat.rawValue)
                                .font(.system(size: 11, weight: isSelected ? .bold : .medium, design: .rounded))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(isSelected ? Theme.accent : Color.clear)
                        .foregroundColor(isSelected ? .white : .secondary)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(isSelected ? Theme.accent : Theme.innerBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Text("共找到 \(filteredResults.count) 项结果")
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Theme.cardBackground)

            Rectangle()
                .fill(Theme.innerBorder.opacity(0.6))
                .frame(height: 1)

            // MARK: - 搜索结果列表
            if filteredResults.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: searchText.isEmpty ? "magnifyingglass" : "questionmark.folder")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary.opacity(0.4))
                    Text(searchText.isEmpty ? "输入关键字即刻全域检索" : "未找到匹配项")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                    Text(searchText.isEmpty ? "穿透系统日历与提醒事项，支持检索跨任意日期的所有日程与待办" : "换个关键词或切换分类筛选试试")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(.secondary.opacity(0.7))
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(filteredResults) { item in
                            SearchResultRow(item: item) {
                                // 点击跳转定位到对应日程日历日期并平滑滚至目标周
                                if let start = item.startDate {
                                    if let onJumpToDate {
                                        onJumpToDate(start)
                                    } else {
                                        dataManager.selectDate(start, scrollIfNeeded: true)
                                    }
                                }
                                dismiss()
                            }
                        }
                    }
                    .padding(10)
                }
            }

            // MARK: - 底部快捷操作提示栏
            Rectangle()
                .fill(Theme.innerBorder.opacity(0.6))
                .frame(height: 1)

            HStack {
                HStack(spacing: 12) {
                    Label("点击条目跳转至所在日期", systemImage: "arrow.turn.down.right")
                    Label("右键支持快捷安排/删除", systemImage: "cursorarrow.rays")
                }
                .font(.system(size: 10, design: .rounded))
                .foregroundColor(.secondary.opacity(0.75))

                Spacer()

                Button("完成") {
                    dismiss()
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(Color.primary.opacity(0.06))
                .foregroundColor(.primary)
                .clipShape(Capsule())
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.innerBackground.opacity(0.5))
        }
        .frame(width: 580, height: 490)
        .background(Theme.cardBackground)
        .onAppear {
            isSearchFocused = true
            // 弹窗出现即后台预热常驻搜索索引，按键即刻返回
            Task { await dataManager.prewarmGlobalSearchIndex() }
            triggerSearch(query: searchText)
        }
        .onChange(of: searchText) { _, newValue in
            triggerSearch(query: newValue)
        }
    }

    private func triggerSearch(query: String) {
        searchTask?.cancel()
        searchTask = Task {
            let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
            isSearching = true
            let items = await dataManager.performGlobalSearch(query: q)
            guard !Task.isCancelled else { return }
            self.rawSearchResults = items
            self.isSearching = false
        }
    }
}

// MARK: - 全局搜索单行结果项

private struct SearchResultRow: View {
    let item: UnifiedItem
    let onNavigate: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: onNavigate) {
            HStack(spacing: 10) {
                // 图标指示器
                ZStack {
                    Circle()
                        .fill(item.listColor.opacity(0.15))
                        .frame(width: 26, height: 26)

                    Image(systemName: item.type == .event ? "calendar" : (item.isCompleted ? "checkmark.circle.fill" : "checklist"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(item.isCompleted ? .secondary : item.listColor)
                }

                // 标题与信息
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.title)
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundColor(item.isCompleted ? .secondary.opacity(0.7) : .primary)
                            .strikethrough(item.isCompleted)
                            .lineLimit(1)

                        if item.priority > 0 && !item.isCompleted {
                            Text(item.priority == 1 ? "高" : (item.priority == 5 ? "中" : "低"))
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Theme.rose.opacity(0.15))
                                .foregroundColor(Theme.rose)
                                .clipShape(Capsule())
                        }
                    }

                    HStack(spacing: 6) {
                        if let start = item.startDate {
                            Text(DateUtils.formatDayHeader(start))
                                .font(.system(size: 10, design: .rounded))
                                .foregroundColor(.secondary)

                            if let timeStr = item.timeText {
                                Text(timeStr)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        } else {
                            Text("未排期待办池")
                                .font(.system(size: 10, design: .rounded))
                                .foregroundColor(Theme.amber)
                        }

                        if let notes = item.cleanNotes {
                            Text("• \(notes)")
                                .font(.system(size: 10))
                                .foregroundColor(.secondary.opacity(0.7))
                                .lineLimit(1)
                        }

                        Spacer()

                        Text(item.listName)
                            .font(.system(size: 9.5, design: .rounded))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(item.listColor.opacity(0.12))
                            .foregroundColor(item.listColor)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary.opacity(isHovered ? 0.8 : 0.3))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.05) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isHovered ? Theme.innerBorder : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
