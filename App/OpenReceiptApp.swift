import SwiftUI

@main
struct OpenReceiptApp: App {
  @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate
  @State private var library: ReceiptLibraryModel
  @State private var access: ReadingAccess
  @State private var recognitions: ReceiptRecognitionCenter
  @State private var photos: ContactPhotos
  private let services: AppServices

  init() {
    let services = AppServices.launched
    self.services = services
    _library = State(initialValue: ReceiptLibraryModel(storage: .live, recents: .live))
    _photos = State(initialValue: ContactPhotos(client: services.contacts))
    let access = ReadingAccess(client: .standard, store: .live)
    _access = State(initialValue: access)
    _recognitions = State(
      initialValue: ReceiptRecognitionCenter(
        parsingClient: services.parsing,
        storage: .live,
        access: access,
        owner: { try? await PeopleFileStorage.live.owner() }))
  }

  var body: some Scene {
    WindowGroup {
      #if DEBUG
        if let scenario = ScreenshotScenario.launched {
          ScreenshotScenarioView(scenario: scenario)
        } else {
          home
        }
      #else
        home
      #endif
    }
  }

  private var home: some View {
    HomeView()
      .environment(library)
      .environment(recognitions)
      .environment(access)
      .environment(photos)
      .environment(NewReceiptQuickActions.shared)
      .environment(\.contactClient, services.contacts)
      .task { await access.start() }
  }
}

/// The services the app reaches outside itself through: Private Cloud Compute and Contacts.
struct AppServices {
  var parsing = ReceiptParsingClient.standard
  var contacts = ContactClient.live

  /// The live services, or in Debug builds those of the story the app was launched into, which
  /// first erases what a new user wouldn't have.
  static var launched: AppServices {
    #if DEBUG
      if let story = StoryLaunch.launched {
        story.prepare()
        return story.services
      }
    #endif
    return AppServices()
  }
}
