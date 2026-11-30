// Renders SVGs here into preview.png. Run: swift render.swift [name prefix...]
import AppKit
import WebKit

let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { name in
  name.hasSuffix(".svg") && (CommandLine.arguments.count < 2 || CommandLine.arguments.dropFirst().contains { name.hasPrefix($0) })
}.sorted()
let cells = try names.map { name -> String in
  let data = try Data(contentsOf: folder.appendingPathComponent(name)).base64EncodedString()
  let image = { (size: Int) in "<img width=\(size) height=\(size) src='data:image/svg+xml;base64,\(data)'>" }
  return "<div>\(image(440))<p>\(name.dropLast(4))</p><span>\(image(128))\(image(64))\(image(32))</span></div>"
}.joined()
let html = """
  <style>body{margin:0;background:#E9EAEE;font:18px -apple-system;display:grid;grid-template-columns:1fr 1fr;text-align:center}
  div{padding:16px 0}p{margin:0 0 8px;color:#333}span{display:flex;gap:20px;justify-content:center;align-items:center}</style>\(cells)
  """
let app = NSApplication.shared
let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: CGFloat((names.count + 1) / 2) * 660))
view.loadHTMLString(html, baseURL: nil)
DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
  view.takeSnapshot(with: nil) { image, error in
    guard let tiff = image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:])
    else { fatalError("\(String(describing: error))") }
    try! png.write(to: folder.appendingPathComponent("preview.png"))
    exit(0)
  }
}
app.run()
