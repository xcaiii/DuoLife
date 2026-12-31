import Foundation
@preconcurrency import MapKit
import Observation

public struct LocationSuggestion: Identifiable, Hashable, @unchecked Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    fileprivate let completion: MKLocalSearchCompletion

    fileprivate init(completion: MKLocalSearchCompletion) {
        self.title = completion.title
        self.subtitle = completion.subtitle
        self.id = "\(completion.title)|\(completion.subtitle)"
        self.completion = completion
    }

    public static func == (lhs: LocationSuggestion, rhs: LocationSuggestion) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// 基于 Apple MapKit 的轻量地点联想与地理坐标解析服务（按需实例化，无需请求本机定位权限）
@MainActor
@Observable
public final class LocationSearchService: NSObject, MKLocalSearchCompleterDelegate {
    public private(set) var suggestions: [LocationSuggestion] = []
    public private(set) var isSearching: Bool = false
    public private(set) var isResolving: Bool = false
    public private(set) var lastErrorMessage: String? = nil

    @ObservationIgnored
    private let completer: MKLocalSearchCompleter
    @ObservationIgnored
    private var activeSearch: MKLocalSearch?

    public override init() {
        self.completer = MKLocalSearchCompleter()
        super.init()
        self.completer.resultTypes = [.address, .pointOfInterest]
        self.completer.delegate = self
    }

    public func updateQuery(_ rawQuery: String) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        lastErrorMessage = nil
        if trimmed.isEmpty {
            completer.cancel()
            suggestions = []
            isSearching = false
            return
        }
        isSearching = true
        completer.queryFragment = trimmed
    }

    public func clearSuggestions() {
        completer.cancel()
        suggestions = []
        isSearching = false
        lastErrorMessage = nil
    }

    public func resolve(
        _ suggestion: LocationSuggestion,
        proximity: LocationProximity = .none,
        radius: Double = 0
    ) async -> ItemLocation? {
        let request = MKLocalSearch.Request(completion: suggestion.completion)
        return await executeSearch(
            request: request,
            fallbackTitle: Self.composeDisplayTitle(title: suggestion.title, subtitle: suggestion.subtitle),
            proximity: proximity,
            radius: radius
        )
    }

    public func resolveQueryText(
        _ query: String,
        proximity: LocationProximity = .none,
        radius: Double = 0
    ) async -> ItemLocation? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        return await executeSearch(
            request: request,
            fallbackTitle: trimmed,
            proximity: proximity,
            radius: radius
        )
    }

    private func executeSearch(
        request: MKLocalSearch.Request,
        fallbackTitle: String,
        proximity: LocationProximity,
        radius: Double
    ) async -> ItemLocation? {
        activeSearch?.cancel()
        isResolving = true
        lastErrorMessage = nil
        defer { isResolving = false }

        let search = MKLocalSearch(request: request)
        activeSearch = search

        do {
            let response = try await search.start()
            guard let mapItem = response.mapItems.first else {
                lastErrorMessage = "未找到匹配地点"
                return nil
            }
            let coord = Self.extractCoordinate(from: mapItem)
            let resolvedTitle = Self.resolveTitle(from: mapItem, fallback: fallbackTitle)
            suggestions = []
            isSearching = false
            return ItemLocation(
                title: resolvedTitle,
                latitude: coord.latitude,
                longitude: coord.longitude,
                radius: radius,
                proximity: proximity
            )
        } catch {
            if (error as NSError).code != NSUserCancelledError {
                lastErrorMessage = "地点解析失败，可直接使用纯文本位置"
            }
            return nil
        }
    }

    private static func extractCoordinate(from mapItem: MKMapItem) -> CLLocationCoordinate2D {
        if #available(macOS 26.0, *) {
            return mapItem.location.coordinate
        } else {
            return mapItem.placemark.coordinate
        }
    }

    private static func resolveTitle(from mapItem: MKMapItem, fallback: String) -> String {
        let trimmedFallback = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedFallback.isEmpty {
            return trimmedFallback
        }
        return mapItem.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "已定位地点"
    }

    private static func composeDisplayTitle(title: String, subtitle: String) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s == t || t.contains(s) {
            return t
        }
        return "\(t) · \(s)"
    }

    // MARK: - MKLocalSearchCompleterDelegate

    public nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let mapped = completer.results.prefix(5).map { LocationSuggestion(completion: $0) }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.suggestions = mapped
            self.isSearching = false
        }
    }

    public nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isSearching = false
        }
    }
}
