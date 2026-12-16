import Foundation

/// What `make sim` and `make previews` pass the app at launch, as `-Name value`. Only Debug builds
/// read them, so the app as it ships can't be steered from outside.
nonisolated enum LaunchArguments {
  static func string(_ name: String) -> String? {
    #if DEBUG
      UserDefaults.standard.string(forKey: name)
    #else
      nil
    #endif
  }
}
