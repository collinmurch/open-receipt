#if DEBUG
  import Foundation

  /// Notes where the app counts the lines a story runs, so `make e2e` knows which stories a later
  /// change reaches.
  ///
  /// A build that counts lines writes the counts as the app runs, to a file of each launch's own
  /// that `LLVM_PROFILE_FILE` names, among every launch's files. A story passes `STORY_COVERAGE`, a
  /// directory, and the app leaves an empty file there named after its counts, so `make e2e` can
  /// tell each story's counts apart.
  enum StoryCoverage {
    static func start() {
      let environment = ProcessInfo.processInfo.environment
      guard let directory = environment["STORY_COVERAGE"],
        let counts = environment["LLVM_PROFILE_FILE"]
      else { return }
      // %p stands for the process, and %c only says to write the counts as they change.
      let name = URL(filePath: counts).lastPathComponent
        .replacing("%p", with: String(getpid()))
        .replacing("%c", with: "")
      try? FileManager.default.createDirectory(
        atPath: directory, withIntermediateDirectories: true)
      FileManager.default.createFile(atPath: "\(directory)/\(name)", contents: nil)
    }
  }
#endif
