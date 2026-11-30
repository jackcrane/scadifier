// Fills the app's AppIcon set from one SVG. Run: swift export.swift e-braces-logo-white.svg
import AppKit
import WebKit

let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let set = folder.appendingPathComponent("../../Scadifier/Resources/Assets.xcassets/AppIcon.appiconset").standardized
let svg = try Data(contentsOf: folder.appendingPathComponent(CommandLine.arguments[1])).base64EncodedString()
let slots = [16, 32, 128, 256, 512].flatMap { size in [(size, 1), (size, 2)] }
let script = """
  const image = new Image();
  image.src = 'data:image/svg+xml;base64,\(svg)';
  await image.decode();
  return sizes.map(size => {
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = size;
    canvas.getContext('2d').drawImage(image, 0, 0, size, size);
    return canvas.toDataURL('image/png').split(',')[1];
  });
  """
let app = NSApplication.shared
let view = WKWebView()
view.callAsyncJavaScript(script, arguments: ["sizes": slots.map { $0.0 * $0.1 }], in: nil, in: .page) { result in
  do {
    let pngs = try result.get() as! [String]
    var images: [[String: String]] = []
    for ((size, scale), png) in zip(slots, pngs) {
      let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
      try Data(base64Encoded: png)!.write(to: set.appendingPathComponent(name))
      images.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(size)x\(size)"])
    }
    let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
    try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
      .write(to: set.appendingPathComponent("Contents.json"))
    exit(0)
  } catch {
    fatalError("\(error)")
  }
}
app.run()
