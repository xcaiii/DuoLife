import Foundation
import SwiftUI

public enum AppMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case work = "work"
    case life = "life"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .work: return "工作模式"
        case .life: return "生活模式"
        }
    }

    public var shortTitle: String {
        switch self {
        case .work: return "工作"
        case .life: return "生活"
        }
    }

    public var englishTitle: String {
        switch self {
        case .work: return "Work"
        case .life: return "Life"
        }
    }

    public var icon: String {
        switch self {
        case .work: return "briefcase.fill"
        case .life: return "house.fill"
        }
    }

    public var description: String {
        switch self {
        case .work: return "聚焦工作日程、项目待办与会议安排"
        case .life: return "关注生活作息、个人事务与家庭琐事"
        }
    }

    public var tintColor: Color {
        switch self {
        case .work: return Color(red: 0.96, green: 0.56, blue: 0.10) // 活力工作橙 / 暖橙黄
        case .life: return Color(red: 0.16, green: 0.71, blue: 0.44) // 清新生活绿
        }
    }
}
