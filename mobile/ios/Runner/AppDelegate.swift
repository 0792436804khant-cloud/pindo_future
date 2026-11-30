import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let antiPiracyChannelName = "pindo_future/anti_piracy"
  private var antiPiracyChannel: FlutterMethodChannel?
  private var secureField: UITextField?
  private var isSecureModeActive = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    setupScreenProtectionListeners()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let controller = window?.rootViewController as? FlutterViewController {
      setupMethodChannel(messenger: controller.binaryMessenger)
    }
  }

  private func setupMethodChannel(messenger: FlutterBinaryMessenger) {
    antiPiracyChannel = FlutterMethodChannel(name: antiPiracyChannelName, binaryMessenger: messenger)
    antiPiracyChannel?.setMethodCallHandler { [weak self] (call, result) in
      switch call.method {
      case "enableSecureMode":
        DispatchQueue.main.async {
          self?.setSecureLayerEnabled(true)
          result(true)
        }
      case "disableSecureMode":
        DispatchQueue.main.async {
          self?.setSecureLayerEnabled(false)
          result(true)
        }
      case "isSecureModeActive":
        result(self?.isSecureModeActive ?? false)
      case "isScreenCaptureDetected":
        if #available(iOS 11.0, *) {
          result(UIScreen.main.isCaptured)
        } else {
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func setSecureLayerEnabled(_ enabled: Bool) {
    isSecureModeActive = enabled
    guard let window = self.window else { return }

    if enabled {
      if secureField == nil {
        let field = UITextField()
        field.isUserInteractionEnabled = false
        field.isSecureTextEntry = true
        window.addSubview(field)
        field.centerYAnchor.constraint(equalTo: window.centerYAnchor).isActive = true
        field.centerXAnchor.constraint(equalTo: window.centerXAnchor).isActive = true
        window.layer.superlayer?.addSublayer(field.layer)
        field.layer.sublayers?.last?.addSublayer(window.layer)
        secureField = field
      }
      secureField?.isSecureTextEntry = true
    } else {
      secureField?.isSecureTextEntry = false
    }
  }

  private func setupScreenProtectionListeners() {
    if #available(iOS 11.0, *) {
      NotificationCenter.default.addObserver(
        forName: UIScreen.capturedDidChangeNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        let isCaptured = UIScreen.main.isCaptured
        self?.antiPiracyChannel?.invokeMethod("onScreenCaptureChanged", arguments: isCaptured)
      }
    }

    NotificationCenter.default.addObserver(
      forName: UIApplication.userDidTakeScreenshotNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.antiPiracyChannel?.invokeMethod("onScreenshotAttempt", arguments: nil)
    }
  }
}
