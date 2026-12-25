import AppKit
import Testing
@testable import WorkApp

@MainActor
@Suite struct IdentityTests {
    @Test(arguments: AppIcon.allCases) func iconRendersAtEverySize(icon: AppIcon) throws {
        for size in AppIcon.sizes {
            let image = try #require(icon.image(pixels: size))
            #expect(image.width == size && image.height == size)
            let pixels = try pixels(of: image)
            let colors = Set(stride(from: 0, to: pixels.count, by: 4).map { Array(pixels[$0..<$0 + 4]) })
            #expect(colors.count > 8)
            #expect(pixels[(size / 2 * size + size / 2) * 4 + 3] == 255)
            #expect(pixels[3] == 0)
        }
    }

    @Test(arguments: AppIcon.allCases) func menuBarStatesDiffer(icon: AppIcon) throws {
        for side in StatusIcon.sides {
            for scale in [1, 2] {
                let length = Int(side) * scale
                let states = try [false, true].map { needsAttention in
                    let image = StatusIcon.image(needsAttention: needsAttention, style: icon, side: side)
                    #expect(image.isTemplate)
                    #expect(image.size == NSSize(width: side, height: side))
                    var frame = CGRect(x: 0, y: 0, width: length, height: length)
                    let pixels = try pixels(of: #require(image.cgImage(forProposedRect: &frame, context: nil, hints: nil)), side: length)
                    return stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] > 127 }
                }
                #expect(states.allSatisfy { $0.contains(true) && $0.contains(false) })
                #expect(zip(states[0], states[1]).filter { $0 != $1 }.count >= 20 * scale * scale)
            }
        }
    }

    @Test(arguments: AppIcon.allCases) func menuBarGlyphStaysInsideItsFrame(icon: AppIcon) {
        for side in StatusIcon.sides {
            for needsAttention in [false, true] {
                let bounds = StatusIcon.path(needsAttention: needsAttention, style: icon, side: side).boundingBoxOfPath
                #expect(CGRect(x: 0, y: 0, width: side, height: side).contains(bounds))
            }
        }
    }

    private func pixels(of image: CGImage, side: Int? = nil) throws -> [UInt8] {
        let side = side ?? image.width
        let context = try #require(IconBrush.canvas(width: side, height: side))
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let data = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<side).flatMap { row in Array(UnsafeBufferPointer(start: data + row * context.bytesPerRow, count: side * 4)) }
    }
}
