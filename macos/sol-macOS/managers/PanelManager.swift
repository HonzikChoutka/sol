import Cocoa
import os

// TEMP perf probe: logs main-thread stalls and the show path.
// Read with: log stream --predicate 'subsystem == "sol.perf"'
let perfLog = Logger(subsystem: "sol.perf", category: "perf")
var perfT0: CFAbsoluteTime = 0
func perfMark(_ what: String) {
  let ms = (CFAbsoluteTimeGetCurrent() - perfT0) * 1000
  perfLog.log("\(what, privacy: .public) +\(ms, format: .fixed(precision: 1), privacy: .public)ms")
}
private var perfBusySince: CFAbsoluteTime = 0
let perfObserver: CFRunLoopObserver = {
  let o = CFRunLoopObserverCreateWithHandler(
    nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue, true, 0
  ) { _, activity in
    let now = CFAbsoluteTimeGetCurrent()
    if activity == .afterWaiting {
      perfBusySince = now
    } else if perfBusySince > 0 {
      let ms = (now - perfBusySince) * 1000
      if ms > 8 { perfMark("main busy \(String(format: "%.1f", ms))ms") }
    }
  }!
  CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
  return o
}()

enum PreferredScreen {
  case frontmost
  case withMouse
}

@objc class PanelManager: NSObject {
  let baseSize = NSSize(width: 700, height: 450)
  public var preferredScreen: PreferredScreen = .frontmost
  private let mainWindow: Panel = Panel(contentRect: .zero)
  private var rootView: NSView?
  private let screenDetector = ScreenDetector()

  @objc static public let shared = PanelManager()

  public func setRootView(_ rootView: NSView) {
    mainWindow.contentView!.addSubview(rootView)
    self.rootView = rootView
  }

  @objc func showWindow(target: String? = nil) {
    _ = perfObserver
    perfT0 = CFAbsoluteTimeGetCurrent()
    perfMark("show: start")

    guard let screen = getPreferredScreen() else {
      return
    }
    perfMark("show: screen picked")

    let yOffset = screen.visibleFrame.height * 0.3
    let x = screen.visibleFrame.midX - baseSize.width / 2
    let y = screen.visibleFrame.midY - mainWindow.frame.height + yOffset
    mainWindow.setFrameOrigin(NSPoint(x: floor(x), y: floor(y)))

    mainWindow.setIsVisible(true)

    mainWindow.makeKeyAndOrderFront(self)
    perfMark("show: ordered front")
    CATransaction.setCompletionBlock { perfMark("show: first commit done") }

    SolEmitter.sharedInstance.onShow(target: nil)
    perfMark("show: onShow emitted")
  }

  @objc func hideWindow() {
    mainWindow.setIsVisible(false)
    SolEmitter.sharedInstance.onHide()
  }

  @objc func resetSize() {
    let origin = CGPoint(x: 0, y: 0)
    let size = baseSize
    let frame = NSRect(origin: origin, size: size)
    mainWindow.setFrame(frame, display: false)
    mainWindow.center()
  }

  @objc func setHeight(_ height: Int) {
    var finalHeight = height
    if height == 0 {
      finalHeight = Int(baseSize.height)
    }

    perfMark("setHeight \(height)")
    let size = NSSize(width: Int(baseSize.width), height: finalHeight)
    // Keep layout updates on the displayed panel's screen. Re-evaluating the
    // cursor here can mix an old X coordinate with another display's Y.
    guard let screen = (mainWindow.isVisible ? mainWindow.screen : nil)
      ?? getPreferredScreen() else { return }

    let yOffset = screen.visibleFrame.height * 0.3
    let y = screen.visibleFrame.midY - CGFloat(finalHeight) + yOffset

    let frame = NSRect(
      x: mainWindow.frame.minX, y: y, width: baseSize.width, height: CGFloat(finalHeight))
    self.mainWindow.setFrame(frame, display: true)

    self.rootView?.setFrameSize(size)

    self.rootView?.setFrameOrigin(NSPoint(x: 0, y: 0))
  }

  @objc func setRelativeSize(_ proportion: Double) {
    guard let screenSize = NSScreen.main?.frame.size else {
      return
    }

    let origin = CGPoint(x: 0, y: 0)
    let size = CGSize(
      width: screenSize.width * CGFloat(proportion),
      height: screenSize.height * CGFloat(proportion)
    )

    let frame = NSRect(origin: origin, size: size)
    mainWindow.setFrame(frame, display: false)
    mainWindow.center()
  }

  func toggle() {
    if mainWindow.isVisible {
      hideWindow()
    } else {
      showWindow()
    }
  }

  func setPreferredScreen(_ preferredScreen: PreferredScreen) {
    self.preferredScreen = preferredScreen
  }

  func getPreferredScreen() -> NSScreen? {
    return self.preferredScreen == .frontmost
      ? getFrontmostScreen()
      : (getScreenWithMouse() ?? NSScreen.screens.first)
  }

  func getFrontmostScreen() -> NSScreen? {
    // With one display there is nothing to choose, so skip the Accessibility round trip
    // to the frontmost app (it blocks until that app answers).
    let screens = NSScreen.screens
    if screens.count == 1 { return screens.first }

    // While the panel itself is key/frontmost (e.g. typing in an already-open
    // window), fall back to its own screen instead of re-detecting, since the
    // "frontmost application" at that point is Sol itself.
    if mainWindow.isVisible, mainWindow.isKeyWindow {
      return mainWindow.screen ?? getScreenWithMouse() ?? NSScreen.screens.first
    }

    let usableScreens = screenDetector.detectScreens(
      containing: AccessibilityElement.frontmostWindowRect())
    return usableScreens?.currentScreen ?? getScreenWithMouse() ?? NSScreen.screens.first
  }

}
