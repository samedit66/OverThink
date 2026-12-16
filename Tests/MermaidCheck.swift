import AppKit
// Run with swift Tests/MermaidCheck.swift path/to/mermaid.min.js example.mmd ...
import WebKit

let app = NSApplication.shared
let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 800))
let script = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
let inputs = CommandLine.arguments.dropFirst(2)
Task { @MainActor in
  do {
    _ = try await view.evaluateJavaScript(script + "\n;void 0")
    for (index, path) in inputs.enumerated() {
      let source = try String(contentsOfFile: path, encoding: .utf8)
      let result = try await view.callAsyncJavaScript(
        """
        mermaid.initialize({startOnLoad:false, securityLevel:"strict"});
        const {svg} = await mermaid.render(identifier,source);
        return svg;
        """, arguments: ["source": source, "identifier": "fixture\(index)"], in: nil,
        contentWorld: .page)
      guard let svg = result as? String, svg.contains("<svg"), !svg.contains("Syntax error") else {
        exit(1)
      }
      try svg.write(toFile: path + ".svg", atomically: true, encoding: .utf8)
      print(path, svg.utf8.count)
    }
    exit(inputs.isEmpty ? 1 : 0)
  } catch {
    print(error as NSError, (error as NSError).userInfo)
    exit(1)
  }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 45) { exit(2) }
app.run()
