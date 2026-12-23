import AppKit

@main
struct IconWriter {
  static func main() throws {
    // Generate the application icon at each native macOS resolution.
    let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
      for density in [1, 2] {
        let pixels = points * density
        let image = ApplicationIcon.bitmap(pixels: pixels)
        let suffix = density == 1 ? "" : "@2x"
        let filename = "icon_\(points)x\(points)\(suffix).png"
        try image.representation(using: .png, properties: [:])!.write(
          to: directory.appendingPathComponent(filename))
      }
    }
  }
}
