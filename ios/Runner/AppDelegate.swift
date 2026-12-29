import Vision
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let messenger = engineBridge.pluginRegistry.registrar(forPlugin: "RollfoldPortrait")?.messenger() else { return }
    let portrait = FlutterMethodChannel(name: "rollfold/portrait", binaryMessenger: messenger)
    portrait.setMethodCallHandler { call, result in
      guard call.method == "face", let bytes = call.arguments as? FlutterStandardTypedData else {
        result(FlutterMethodNotImplemented)
        return
      }
      let data = bytes.data
      DispatchQueue.global(qos: .userInitiated).async {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(data: data, options: [:]).perform([request])
        let face = request.results?.max { $0.boundingBox.width < $1.boundingBox.width }
        let position = face.map { observation -> [Double] in
          let rect = observation.boundingBox
          return [Double(rect.midX + rect.width * 0.28), Double(1 - rect.midY + rect.height * 0.03),
                  Double(max(rect.width, rect.height) * 0.31)]
        }
        DispatchQueue.main.async { result(position) }
      }
    }

  }
}
