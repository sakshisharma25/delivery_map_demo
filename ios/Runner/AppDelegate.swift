import Flutter
import UIKit
import GoogleMaps   // ✅ ADD THIS

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {

    // ✅ ADD YOUR GOOGLE MAPS API KEY HERE
    GMSServices.provideAPIKey("AIzaSyAgy0gpRqbKDU4MpyPR3guaEry4tJiBVrE")

    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
