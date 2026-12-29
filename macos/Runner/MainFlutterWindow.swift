import Vision
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    let messenger = flutterViewController.engine.binaryMessenger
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


    super.awakeFromNib()
  }
}
