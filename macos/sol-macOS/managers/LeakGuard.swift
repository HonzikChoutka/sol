import Cocoa
import os

// Backstop for resource leaks. Sol runs for weeks, so even a tiny leak (ours, a dependency's or
// macOS's own) eventually makes it slow. Every 10 minutes this logs how many Mach ports and how
// much memory Sol holds, and if either is far beyond normal it restarts Sol without showing it,
// but only while the panel is hidden and nobody is using the Mac. Read the log with:
//   /usr/bin/log show --last 1d --predicate 'subsystem == "sol.perf" AND category == "health"'
//
// The limits are user defaults, so they can be overridden for one launch to test this:
//   open -a Sol --args -leakGuardInterval 5 -leakGuardMaxPorts 100 -leakGuardIdle 0 -leakGuardMinUptime 0
final class LeakGuard {
  static let shared = LeakGuard()
  static let relaunchedArgument = "--relaunched-by-leak-guard"

  private let log = Logger(subsystem: "sol.perf", category: "health")
  private let launched = ProcessInfo.processInfo.systemUptime
  private var timer: Timer?

  func start() {
    let defaults = UserDefaults.standard
    defaults.register(defaults: [
      "leakGuardInterval": 600.0,  // seconds between checks
      "leakGuardMaxPorts": 5000,  // a healthy Sol holds a few hundred
      "leakGuardMaxMemoryMB": 1024,  // a healthy Sol uses 100-300 MB
      "leakGuardIdle": 300.0,  // seconds without keyboard or mouse input before restarting
      "leakGuardMinUptime": 3600.0,  // never restart more often than this
    ])
    let timer = Timer(
      timeInterval: max(1, defaults.double(forKey: "leakGuardInterval")), repeats: true
    ) { [weak self] _ in self?.check() }
    timer.tolerance = timer.timeInterval / 10
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  private func check() {
    let defaults = UserDefaults.standard
    let ports = Self.machPortCount()
    let memoryMB = Self.memoryFootprintMB()
    log.log("ports \(ports, privacy: .public), memory \(memoryMB, privacy: .public) MB")

    guard
      ports > defaults.integer(forKey: "leakGuardMaxPorts")
        || memoryMB > defaults.integer(forKey: "leakGuardMaxMemoryMB")
    else { return }

    let uptime = ProcessInfo.processInfo.systemUptime - launched
    let anyInput = CGEventType(rawValue: ~0)!
    let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    guard
      uptime >= defaults.double(forKey: "leakGuardMinUptime"),
      idle >= defaults.double(forKey: "leakGuardIdle"),
      !PanelManager.shared.isPanelVisible
    else {
      log.error("over the limit, restarting once Sol is hidden and the Mac is idle")
      return
    }

    log.error("over the limit, restarting")
    relaunch()
  }

  private func relaunch() {
    // The helper waits for this process to be gone, so two Sols never fight over the hotkeys.
    let helper = Process()
    helper.executableURL = URL(fileURLWithPath: "/bin/sh")
    helper.arguments = [
      "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\" --args \"$3\"",
      "sol-relaunch", String(getpid()), Bundle.main.bundlePath, Self.relaunchedArgument,
    ]
    do {
      try helper.run()
      timer?.invalidate()
      NSApplication.shared.terminate(nil)
    } catch {
      log.error("could not restart: \(error.localizedDescription, privacy: .public)")
    }
  }

  static func machPortCount() -> Int {
    var names: mach_port_name_array_t?
    var nameCount: mach_msg_type_number_t = 0
    var types: mach_port_type_array_t?
    var typeCount: mach_msg_type_number_t = 0
    guard mach_port_names(mach_task_self_, &names, &nameCount, &types, &typeCount) == KERN_SUCCESS
    else { return 0 }
    let stride = MemoryLayout<natural_t>.stride
    vm_deallocate(
      mach_task_self_, vm_address_t(bitPattern: names), vm_size_t(Int(nameCount) * stride))
    vm_deallocate(
      mach_task_self_, vm_address_t(bitPattern: types), vm_size_t(Int(typeCount) * stride))
    return Int(nameCount)
  }

  static func memoryFootprintMB() -> Int {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride)
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : 0
  }
}
