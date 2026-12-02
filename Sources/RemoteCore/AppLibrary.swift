import Foundation

public struct InstalledApp: Identifiable, Equatable {
    public let id: String
    public let title: String
    public init(id: String, title: String) { self.id = id; self.title = title }

    public static func decodeCatalog(_ payload: [String: Any]) throws -> [InstalledApp] {
        guard payload["returnValue"] as? Bool != false, let rows = payload["apps"] as? [[String: Any]] else {
            throw RemoteError.message("The TV did not provide a valid installed-app list.")
        }
        var seen = Set<String>()
        return rows.compactMap { row -> InstalledApp? in
            guard let id = row["id"] as? String, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !isInputLauncher(id), seen.insert(id).inserted else { return nil }
            let title = (row["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return InstalledApp(id: id, title: title.flatMap { $0.isEmpty ? nil : $0 } ?? id)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    public static func isInputLauncher(_ id: String) -> Bool {
        let value = id.lowercased()
        return value.hasPrefix("com.webos.app.hdmi") || value.hasPrefix("com.webos.app.externalinput.")
            || ["com.webos.app.av", "com.webos.app.component", "com.webos.app.scart"].contains(value)
    }
}

public struct AppLibrary {
    public private(set) var apps: [InstalledApp]
    public private(set) var favoriteIDs: [String]
    public var favorites: [InstalledApp] { favoriteIDs.compactMap { id in apps.first { $0.id == id } } }

    public init(apps: [InstalledApp] = [], favoriteIDs: [String] = []) {
        self.apps = apps
        var seen = Set<String>()
        self.favoriteIDs = favoriteIDs.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    public mutating func replaceApps(_ apps: [InstalledApp]) {
        self.apps = apps
        let installed = Set(apps.map(\.id))
        favoriteIDs.removeAll { !installed.contains($0) }
    }
    public func search(_ query: String) -> [InstalledApp] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? apps : apps.filter { $0.title.localizedStandardContains(term) || $0.id.localizedStandardContains(term) }
    }
    public mutating func setFavorite(_ id: String, selected: Bool) {
        if selected {
            guard apps.contains(where: { $0.id == id }), !favoriteIDs.contains(id) else { return }
            favoriteIDs.append(id)
        } else { favoriteIDs.removeAll { $0 == id } }
    }
    public mutating func moveFavorites(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard !offsets.isEmpty, offsets.allSatisfy({ favoriteIDs.indices.contains($0) }),
              (0...favoriteIDs.count).contains(destination) else { return }
        let moved = offsets.map { favoriteIDs[$0] }
        var remaining = favoriteIDs.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let insertion = destination - offsets.filter { $0 < destination }.count
        remaining.insert(contentsOf: moved, at: insertion)
        favoriteIDs = remaining
    }
}

public struct TVInput: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let connected: Bool
    public let appID: String?
    public init(id: String, title: String, connected: Bool, appID: String? = nil) {
        self.id = id; self.title = title; self.connected = connected; self.appID = appID
    }
    public static func decodeCatalog(_ payload: [String: Any]) throws -> [TVInput] {
        guard payload["returnValue"] as? Bool != false, let rows = payload["devices"] as? [[String: Any]] else {
            throw RemoteError.message("The TV did not provide a valid input list.")
        }
        var seen = Set<String>()
        return rows.compactMap { row in
            guard let id = row["id"] as? String, !id.isEmpty, seen.insert(id).inserted else { return nil }
            let label = (row["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return TVInput(id: id, title: label.flatMap { $0.isEmpty ? nil : $0 } ?? id,
                           connected: row["connected"] as? Bool ?? false, appID: row["appId"] as? String)
        }
    }
}
