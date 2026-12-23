import AppKit
import Foundation

let args = CommandLine.arguments
guard args.count == 3 else { fatalError("usage: launch-html BROWSIFY_APP FIXTURE_DIR") }
let app = URL(fileURLWithPath: args[1]).resolvingSymlinksInPath()
let root = URL(fileURLWithPath: args[2]).resolvingSymlinksInPath()
let receiver = root.appendingPathComponent("Receiver.app")
let input = root.appendingPathComponent("input/report 日本語 space.html")
let receipt = root.appendingPathComponent("received.txt")
let appID = "to.yumi.Browsify.HTMLFixture"
let receiverID = "to.yumi.Browsify.HTMLReceiverFixture"
guard Bundle(url: app)?.bundleIdentifier == appID,
      Bundle(url: receiver)?.bundleIdentifier == receiverID,
      NSRunningApplication.runningApplications(withBundleIdentifier: appID).isEmpty,
      NSRunningApplication.runningApplications(withBundleIdentifier: receiverID).isEmpty,
      !FileManager.default.fileExists(atPath: receipt.path) else {
    fatalError("expected isolated, cold fixture applications and no receipt")
}

func cleanup(_ id: String, _ bundle: URL) {
    for process in NSRunningApplication.runningApplications(withBundleIdentifier: id)
        where process.bundleURL?.resolvingSymlinksInPath() == bundle.resolvingSymlinksInPath() {
        process.terminate()
    }
}

let config = NSWorkspace.OpenConfiguration()
config.arguments = ["--demo-data", "--hosted-html-receiver=\(receiver.path)"]
config.activates = false
var launchError: Error?
var delivered = false
NSWorkspace.shared.open([input], withApplicationAt: app, configuration: config) { process, error in
    DispatchQueue.main.async {
        launchError = error
        delivered = process?.bundleIdentifier == appID && error == nil
    }
}

let deadline = Date().addingTimeInterval(30)
var found = false
while Date() < deadline && launchError == nil {
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    if delivered, (try? String(contentsOf: receipt, encoding: .utf8))
        == "received original HTML and adjacent relative resource\n" {
        found = true
        break
    }
}
cleanup(appID, app)
cleanup(receiverID, receiver)
guard found else { fatalError("Cold LaunchServices handoff not confirmed; launch error: \(String(describing: launchError))") }
print("Cold LaunchServices HTML forwarding confirmed by independent receiver (not browser rendering)")
