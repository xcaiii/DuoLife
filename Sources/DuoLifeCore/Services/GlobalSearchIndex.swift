import Foundation

/// 轻量化常驻全局搜索索引：预构建连续 UTF-8 小写字节块 + 原生 memmem 子串检索
/// 支持跨 Work/Life 模式按 listID 集合实时过滤，避免每次击键重复跨进程扫描 3 年 EventKit 语料
public struct GlobalSearchIndex: Sendable {
    private struct Entry: Sendable {
        let item: UnifiedItem
        let utf8Bytes: [UInt8]
        let startRefTime: Double
        let hasDate: Bool
    }

    private let entries: [Entry]

    public var count: Int { entries.count }

    public init(items: [UnifiedItem]) {
        var seen = Set<String>()
        seen.reserveCapacity(items.count)
        var built: [Entry] = []
        built.reserveCapacity(items.count)

        for item in items {
            guard seen.insert(item.id).inserted else { continue }
            var blob = item.title
            if let notes = item.notes, !notes.isEmpty {
                blob.append("\n")
                blob.append(notes)
            }
            if let location = item.location, !location.title.isEmpty {
                blob.append("\n")
                blob.append(location.title)
            }
            if !item.listName.isEmpty {
                blob.append("\n")
                blob.append(item.listName)
            }
            let lowered = blob.lowercased()
            let hasDate = (item.startDate != nil)
            let refTime = item.startDate?.timeIntervalSinceReferenceDate ?? Double.greatestFiniteMagnitude
            built.append(Entry(
                item: item,
                utf8Bytes: Array(lowered.utf8),
                startRefTime: refTime,
                hasDate: hasDate
            ))
        }
        self.entries = built
    }

    /// 执行纯内存 UTF-8 字节级子串检索与排序（3000 条语料约 ~0.12ms）
    public func search(
        query: String,
        allowedListIDs: Set<String>? = nil,
        todayStart: Date = DateUtils.startOfDay(for: Date())
    ) -> [UnifiedItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let qBytes = Array(trimmed.lowercased().utf8)
        guard !qBytes.isEmpty else { return [] }

        let todayRef = todayStart.timeIntervalSinceReferenceDate
        var matched: [(item: UnifiedItem, distance: Double, hasDate: Bool)] = []

        qBytes.withUnsafeBufferPointer { qBuf in
            guard let qPtr = qBuf.baseAddress else { return }
            let qLen = qBuf.count

            for entry in entries {
                if let allowed = allowedListIDs, !allowed.contains(entry.item.listID) {
                    continue
                }
                let isMatch = entry.utf8Bytes.withUnsafeBufferPointer { dBuf -> Bool in
                    guard let dPtr = dBuf.baseAddress, dBuf.count >= qLen else { return false }
                    return memmem(dPtr, dBuf.count, qPtr, qLen) != nil
                }
                if isMatch {
                    let dist = entry.hasDate ? abs(entry.startRefTime - todayRef) : Double.greatestFiniteMagnitude
                    matched.append((entry.item, dist, entry.hasDate))
                }
            }
        }

        matched.sort { a, b in
            if a.item.isCompleted != b.item.isCompleted {
                return !a.item.isCompleted && b.item.isCompleted
            }
            if a.hasDate && b.hasDate {
                if a.distance != b.distance {
                    return a.distance < b.distance
                }
            } else if a.hasDate != b.hasDate {
                return a.hasDate && !b.hasDate
            }
            return a.item.title < b.item.title
        }

        return matched.map(\.item)
    }
}
