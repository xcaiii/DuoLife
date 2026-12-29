import Foundation
import Security

public enum LinearKeychainError: LocalizedError {
    case unexpectedStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "macOS 钥匙串操作失败 (OSStatus: \(status))"
        }
    }
}

/// 将 Linear Personal API Key 安全存储在 macOS Keychain 中，并在进程内缓存以消除重复 securityd IPC
public enum LinearKeychainStore {
    private static let service = "com.xcai.DuoLife.linear"
    private static let account = "personal_api_key"

    private final class CacheBox: @unchecked Sendable {
        private let lock = NSLock()
        private var isLoaded: Bool = false
        private var cachedKey: String? = nil
        private var readCount: Int = 0

        var totalReads: Int {
            lock.lock()
            defer { lock.unlock() }
            return readCount
        }

        func loadOrFetch(_ fetcher: () -> String?) -> String? {
            lock.lock()
            if isLoaded {
                let value = cachedKey
                lock.unlock()
                return value
            }
            lock.unlock()

            let fetched = fetcher()

            lock.lock()
            if !isLoaded {
                cachedKey = fetched
                isLoaded = true
                readCount += 1
            }
            let result = cachedKey
            lock.unlock()
            return result
        }

        func updateCache(_ key: String?) {
            lock.lock()
            cachedKey = key
            isLoaded = true
            lock.unlock()
        }

        func resetForTesting() {
            lock.lock()
            isLoaded = false
            cachedKey = nil
            readCount = 0
            lock.unlock()
        }
    }

    private static let cache = CacheBox()

    /// 供测试与性能验收验证实际触发 SecItemCopyMatching 的 IPC 次数
    public static var totalKeychainReadCount: Int {
        cache.totalReads
    }

    public static func resetCacheForTesting() {
        cache.resetForTesting()
    }

    public static func loadAPIKey(using fetcher: (() -> String?)? = nil) -> String? {
        cache.loadOrFetch {
            if let fetcher {
                return fetcher()
            }
            return fetchFromKeychain()
        }
    }

    private static func fetchFromKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func saveAPIKey(_ rawKey: String) throws {
        let cleaned = normalizeAPIKey(rawKey)
        guard !cleaned.isEmpty else {
            try deleteAPIKey()
            return
        }

        let data = Data(cleaned.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            cache.updateCache(cleaned)
            return
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw LinearKeychainError.unexpectedStatus(addStatus)
            }
            cache.updateCache(cleaned)
            return
        }
        throw LinearKeychainError.unexpectedStatus(updateStatus)
    }

    public static func deleteAPIKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw LinearKeychainError.unexpectedStatus(status)
        }
        cache.updateCache(nil)
    }

    /// 去除误贴的空白与 Bearer 前缀（Linear Personal API Key 直接传原始 Key）
    public static func normalizeAPIKey(_ rawKey: String) -> String {
        var key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.lowercased().hasPrefix("bearer ") {
            key = String(key.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return key
    }
}
