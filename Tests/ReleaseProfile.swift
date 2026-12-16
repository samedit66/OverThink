import CoreGraphics
import Foundation
import OverThinkCore

func makeData(_ count: Int, _ links: Int, sequence: Bool = false, copies: Int = 1) throws -> Data {
  let ids = (0..<count).map { _ in UUID().uuidString }
  let names = ids.enumerated().map { i, id in
    ["id": id, "kind": sequence ? "participant" : "class", "name": "Service\(i)"]
  }
  let edges = (0..<links).map { i in
    [
      "id": UUID().uuidString, "kind": sequence ? "synchronous" : "association",
      "from": ids[i % count], "to": ids[(i + 1 + i / count) % count],
    ]
  }
  let model: [String: Any] = ["classes": sequence ? [] : names, "relations": sequence ? [] : edges]
  let diagrams: [[String: Any]] = (0..<copies).map { i in
    var d: [String: Any] = [
      "id": UUID().uuidString, "name": "View\(i)", "type": sequence ? "sequence" : "class",
      "nodes": sequence ? [] : ids.map { ["elementId": $0] },
      "relations": sequence ? [] : edges.compactMap { $0["id"] },
    ]
    if sequence { d["sequence"] = ["participants": names, "events": edges] }
    return d
  }
  return try JSONSerialization.data(withJSONObject: [
    "id": UUID().uuidString, "version": 2, "name": "Bench", "model": model, "diagrams": diagrams,
  ])
}

func measure(_ count: Int, _ links: Int, sequence: Bool = false, copies: Int = 1) throws {
  let data = try makeData(count, links, sequence: sequence, copies: copies)
  if count == 50 && !sequence && copies == 1 {
    try data.write(to: URL(fileURLWithPath: ".build/window-profile.ot"), options: .atomic)
  }
  let start = CFAbsoluteTimeGetCurrent()
  let project = try Project(data: data)
  let opened = CFAbsoluteTimeGetCurrent()
  let layout = try project.laidOut("View0")
  let laid = CFAbsoluteTimeGetCurrent()
  let preview = try Preview(project: layout, diagram: layout.diagrams[0])
  print(
    "\(count) / \(links) × \(copies) · open \(Int((opened-start)*1000)) ms · layout \(Int((laid-opened)*1000)) ms · warnings \(preview.warnings.count)"
  )
  if count == 50 && !sequence && copies == 1 {
    let c = CGContext(
      data: nil, width: 1440, height: 900, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    var times = [Double]()
    for i in 0..<240 {
      let t = CFAbsoluteTimeGetCurrent()
      c.clear(CGRect(x: 0, y: 0, width: 1440, height: 900))
      c.saveGState()
      c.translateBy(x: -CGFloat(i * 3), y: -CGFloat(i))
      preview.drawScene(c)
      c.restoreGState()
      c.flush()
      times.append((CFAbsoluteTimeGetCurrent() - t) * 1000)
    }
    print("Offscreen redraw p95 ms", times.sorted()[227])
  }
}
try measure(50, 75)
try measure(200, 500)
try measure(50, 1000, sequence: true)
try measure(50, 75, copies: 100)
