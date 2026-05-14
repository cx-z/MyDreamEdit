//
//  AppDelegate.swift
//  Dreamova
//
//  Created by ByteDance on 5/2/26.
//

import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {



    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Boot the Remote Config SDK synchronously so the first
        // `value(for:)` reads (typically from feature flags consulted very
        // early in scene setup) see the persisted `active` snapshot instead
        // of falling through to defaults. The work is pure disk IO and
        // finishes in <5ms in production.
        RemoteConfigClient.shared.bootSynchronously()

        // Kick off Analytics SDK boot async so the persisted queue (if any)
        // starts loading before the scene becomes visible. The transport
        // itself is installed in the SceneDelegate.
        Task {
            await AnalyticsClient.shared.boot(environment: .live)
        }
        return true
    }

    // MARK: UISceneSession Lifecycle

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // Called when a new scene session is being created.
        // Use this method to select a configuration to create the new scene with.
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    func application(_ application: UIApplication, didDiscardSceneSessions sceneSessions: Set<UISceneSession>) {
        // Called when the user discards a scene session.
        // If any sessions were discarded while the application was not running, this will be called shortly after application:didFinishLaunchingWithOptions.
        // Use this method to release any resources that were specific to the discarded scenes, as they will not return.
    }


}

