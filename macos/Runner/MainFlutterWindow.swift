import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    // 允许非聚焦可见窗口与副屏全屏也接收原生悬停事件，使播放页操作浮窗在聚焦/失焦下体验完全一致
    flutterViewController.mouseTrackingMode = .always
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    self.minSize = NSSize(width: 900, height: 580)
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    if let appDelegate = NSApp.delegate as? AppDelegate {
      appDelegate.menuChannel = FlutterMethodChannel(
        name: "bangumi_player/macos_menu",
        binaryMessenger: flutterViewController.engine.binaryMessenger
      )
    }

    super.awakeFromNib()
  }
}
