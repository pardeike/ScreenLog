import Foundation

enum PreferencesStore {
    private static let defaultsKey = "ScreenLog.preferences.v1"

    static func load() -> RecordingPreferences {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else {
            return RecordingPreferences()
        }

        return (try? JSONDecoder().decode(RecordingPreferences.self, from: data)) ?? RecordingPreferences()
    }

    static func save(_ preferences: RecordingPreferences) {
        guard let data = try? JSONEncoder().encode(preferences) else {
            return
        }

        UserDefaults.standard.set(data, forKey: defaultsKey)
    }
}

