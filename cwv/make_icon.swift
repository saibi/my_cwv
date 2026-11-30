import SwiftUI
import AppKit

private func ink(_ hex: UInt32, opacity: Double = 1) -> Color {
    Color(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
          blue: Double(hex & 255) / 255, opacity: opacity)
}

private struct AppIconArtwork: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: [ink(0x222653), ink(0x4856A5)]),
                                               startPoint: .zero,
                                               endPoint: CGPoint(x: size.width, y: size.height)))

            func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat,
                     _ color: UInt32, opacity: Double = 1) {
                let rect = CGRect(x: x, y: y, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(ink(color, opacity: opacity)))
            }

            func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: UInt32) {
                box(x, y, width, height, height / 2, color)
            }

            let sources: [(y: CGFloat, surface: UInt32, text: UInt32)] = [
                (59, 0x63D5BF, 0x244D62),
                (111, 0xF6C981, 0x785527),
                (163, 0xC6BCF2, 0x493D89)
            ]
            for (y, surface, text) in sources {
                let connection = Path { path in
                    path.addLines([
                        CGPoint(x: 81, y: y + 17), CGPoint(x: 93, y: y + 17),
                        CGPoint(x: 118, y: 128), CGPoint(x: 139, y: 128)
                    ])
                }
                context.stroke(connection, with: .color(ink(surface)),
                               style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                box(42, y + 3, 40, 33, 7, 0x111A3A, opacity: 0.38)
                box(40, y, 43, 33, 7, surface)
                bar(47, y + 8, 28, 5, text)
                bar(47, y + 19, 18, 5, text)
            }

            // 읽기 창의 불투명한 본문이 연결선 끝을 가린다.
            box(122, 70, 94, 126, 13, 0x0B1534, opacity: 0.21)
            box(122, 65, 94, 126, 13, 0x5967A7)
            box(122, 92, 94, 99, 13, 0xF8F4E8)
            box(122, 92, 94, 13, 0, 0xF8F4E8)
            bar(134, 75, 70, 7, 0xEAEFED)
            for (index, width) in [CGFloat(57), 50, 54].enumerated() {
                let y = CGFloat(112 + index * 23)
                bar(138, y, width, 7, 0x404A79)
                bar(138, y + 11, width * 0.59, 4, 0x8495B9)
            }
        }
        .frame(width: 256, height: 256)
    }
}

@main
struct MakeIcon {
    @MainActor static func main() {
        guard CommandLine.arguments.count == 2 else {
            print("usage: make_icon <out.png>")
            exit(1)
        }

        let renderer = ImageRenderer(content: AppIconArtwork())
        renderer.scale = 4
        guard let image = renderer.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            print("Could not render the app icon.")
            exit(1)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        guard let opaqueImage = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: opaqueImage).representation(using: .png, properties: [:]) else {
            print("Could not encode the app icon as PNG.")
            exit(1)
        }

        do {
            try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
        } catch {
            print("Could not write the app icon: \(error.localizedDescription)")
            exit(1)
        }
    }
}
