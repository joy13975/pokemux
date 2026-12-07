import Foundation

/// What this installed build is (navigation.md NAV-9b). `refresh.sh` records the commit it built from in Info.plist; a build made another
/// way has none.
enum BuildInfo {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown" }

    static var commit: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "PokemuxBuildCommit") as? String, !value.isEmpty else { return nil }
        return value
    }
}
