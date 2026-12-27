import Cocoa

class StatusBarItemManager {
  static public let shared = StatusBarItemManager()

  // Created once, on the first title, and then reused for the life of the app. macOS leaks
  // the scene behind a status item (3 Mach ports and a CAContext) every time one is created
  // or made visible, and each leaked CAContext slows down every later redraw. This used to
  // create and remove an item every 30 s while there was no upcoming event, which made Sol
  // unusably slow after a couple of weeks. See "Menu bar item leak" in FORK.md.
  private var statusBarItem: NSStatusItem?
  private var currentTitle = ""

  @objc func statusBarItemCallback(_: AnyObject?) {
    SolEmitter.sharedInstance.onStatusBarItemClick()
  }

  func setStatusBarTitle(_ title: String) {
    DispatchQueue.main.async {
      // Called every 30 s, almost always with the title that is already showing.
      guard title != self.currentTitle else { return }
      self.currentTitle = title

      if title.isEmpty {
        self.statusBarItem?.isVisible = false
        return
      }

      let item = self.statusBarItem ?? self.makeStatusBarItem()
      item.button?.title = title
      item.button?.sizeToFit()
      if !item.isVisible {
        item.isVisible = true
      }
    }
  }

  private func makeStatusBarItem() -> NSStatusItem {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.action = #selector(statusBarItemCallback(_:))
    item.button?.target = self
    statusBarItem = item
    return item
  }
}
