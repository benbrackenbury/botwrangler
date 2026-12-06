import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  private var coordinator: AppCoordinator?

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene else { return }
    let window = UIWindow(windowScene: windowScene)
    window.backgroundColor = UIColor(named: "LaunchBackground") ?? Theme.screen
    let coordinator = AppCoordinator(window: window)
    self.coordinator = coordinator
    self.window = window
    coordinator.start()
    window.makeKeyAndVisible()
    for context in connectionOptions.urlContexts {
      AppStore.shared.handleOpenURL(context.url)
    }
    for activity in connectionOptions.userActivities {
      if activity.activityType == NSUserActivityTypeBrowsingWeb, let url = activity.webpageURL {
        AppStore.shared.handleOpenURL(url)
      }
    }
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    for context in URLContexts {
      AppStore.shared.handleOpenURL(context.url)
    }
  }

  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    if userActivity.activityType == NSUserActivityTypeBrowsingWeb, let url = userActivity.webpageURL {
      AppStore.shared.handleOpenURL(url)
    }
  }
}
