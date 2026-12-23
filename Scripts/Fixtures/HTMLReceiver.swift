import AppKit
import Foundation

final class Receiver: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        let root = Bundle.main.bundleURL.deletingLastPathComponent().standardizedFileURL
        let expected = root.appendingPathComponent("input/report 日本語 space.html").resolvingSymlinksInPath()
        guard urls.count == 1, let url = urls.first, url.isFileURL,
              url.resolvingSymlinksInPath().path.precomposedStringWithCanonicalMapping
                == expected.path.precomposedStringWithCanonicalMapping,
              (try? String(contentsOf: url, encoding: .utf8)) == "<html><body><link rel=\"stylesheet\" href=\"resource.css\"></body></html>\n",
              (try? String(contentsOf: URL(string: "resource.css", relativeTo: url)!.absoluteURL, encoding: .utf8))
                == "body { color: black; }\n" else { return }
        do {
            try "received original HTML and adjacent relative resource\n".write(
                to: root.appendingPathComponent("received.txt"), atomically: true, encoding: .utf8)
        } catch {
            fputs("Receiver could not write receipt: \(error)\n", stderr)
        }
        application.terminate(nil)
    }
}

let app = NSApplication.shared
let receiver = Receiver()
app.delegate = receiver
app.setActivationPolicy(.accessory)
app.run()
