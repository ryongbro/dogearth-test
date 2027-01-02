import DogEarthCore
import Foundation
import Observation

/// 이 아이폰에만 두는 설정. 집 위치는 iCloud 백업에도 넣지 않는다.
@Observable final class Preferences {
    var ownerCall: String { didSet { defaults.set(ownerCall, forKey: "ownerCall") } }
    var reminders: ReminderSettings { didSet { save(reminders, "reminders") } }
    var selectedDogIDs: [UUID] { didSet { save(selectedDogIDs, "selectedDogIDs") } }
    private(set) var homeZone: HomeZone?

    private let defaults: UserDefaults
    private let homeURL: URL

    init(defaults: UserDefaults = .standard, directory: URL = .applicationSupportDirectory) {
        self.defaults = defaults
        homeURL = directory.appendingPathComponent("home.json")
        ownerCall = defaults.string(forKey: "ownerCall") ?? ""
        reminders = Self.load("reminders", defaults) ?? ReminderSettings()
        selectedDogIDs = Self.load("selectedDogIDs", defaults) ?? []
        homeZone = (try? Data(contentsOf: homeURL)).flatMap { try? JSONDecoder().decode(HomeZone.self, from: $0) }
    }

    func setHome(_ c: Coordinate?) throws {
        guard let c else {
            if FileManager.default.fileExists(atPath: homeURL.path) { try FileManager.default.removeItem(at: homeURL) }
            homeZone = nil
            return
        }
        let zone = HomeZone(home: c)
        try FileManager.default.createDirectory(at: homeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // 산책 중 화면이 잠긴 동안 다시 켜져도 읽을 수 있어야 집을 가릴 수 있다.
        try JSONEncoder().encode(zone).write(to: homeURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = homeURL
        try url.setResourceValues(values)
        homeZone = zone
    }

    private func save<T: Encodable>(_ v: T, _ key: String) { defaults.set(try? JSONEncoder().encode(v), forKey: key) }
    private static func load<T: Decodable>(_ key: String, _ d: UserDefaults) -> T? { d.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
}
