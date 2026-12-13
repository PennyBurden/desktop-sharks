import AppKit

@main
struct ExportMasks {
    @MainActor
    static func main() throws {
        _ = NSApplication.shared
        let artwork = SharkArtwork()
        let output = FileHandle.standardOutput
        var bytes = [UInt8](repeating: 0, count: 384 * 201)
        for species in SharkSpecies.allCases {
            for view in [SharkProjection.overhead, .profile, .approaching, .receding] {
                let count = view == .overhead || view == .profile ? SharkArtwork.frameCount : 1
                for step in 0..<count {
                    let image = artwork.stencil(for: species, projection: view, phase: step)
                    precondition(image.width == 384 && image.height == 201 && image.bitsPerPixel == 16
                                 && image.alphaInfo == .premultipliedLast)
                    let data = image.dataProvider!.data!
                    let source = CFDataGetBytePtr(data)!
                    for y in 0..<image.height {
                        for x in 0..<image.width {
                            bytes[y * image.width + x] = source[y * image.bytesPerRow + 2 * x + 1]
                        }
                    }
                    try output.write(contentsOf: Data(bytes))
                }
            }
        }
    }
}
