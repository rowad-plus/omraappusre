import Flutter
import PassKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = self.registrar(forPlugin: "OmrawayApplePayButton") {
      registrar.register(
        ApplePayButtonFactory(messenger: registrar.messenger()),
        withId: "omraway/apple_pay_button")
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

/// Apple's own Apple Pay button (App Review guideline 4.9), shown in the pay method sheet
/// (lib/widgets/apple_pay_button.dart). It only reports the tap.
class ApplePayButtonFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    return ApplePayButtonView(frame: frame, viewId: viewId, messenger: messenger)
  }
}

class ApplePayButtonView: NSObject, FlutterPlatformView {
  private let button = PKPaymentButton(paymentButtonType: .plain, paymentButtonStyle: .black)
  private let channel: FlutterMethodChannel

  init(frame: CGRect, viewId: Int64, messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "omraway/apple_pay_button_\(viewId)", binaryMessenger: messenger)
    super.init()
    button.frame = frame
    button.cornerRadius = 10
    button.addTarget(self, action: #selector(pressed), for: .touchUpInside)
  }

  func view() -> UIView { return button }

  @objc private func pressed() { channel.invokeMethod("pressed", arguments: nil) }
}
