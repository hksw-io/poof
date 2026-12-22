import CoreGraphics
import Testing

@testable import Poof

@Suite("Transition layout")
struct PoofLayoutTests {
  @Test("Small views use the measured 42-point reference size")
  func minimumReferenceSize() {
    let side = PoofLayout.fieldSide(
      for: CGSize(width: 12, height: 12),
      fieldScale: 2
    )

    #expect(side == 84)
  }

  @Test("Wide rows keep overscan bounded")
  func wideRow() {
    let size = PoofLayout.canvasSize(
      for: CGSize(width: 4_000, height: 44),
      fieldScale: 3,
      coversSource: true
    )

    // Only as wide as the row and its margins, however far it stretches.
    #expect((4_000...4_110).contains(size.width))
    #expect(size.height == 480)
  }

  @Test("Overscan pads the canvas without scaling the artwork")
  func fieldScalePadsWithoutScaling() {
    let size = CGSize(width: 84, height: 84)
    let artSide = PoofLayout.artSide(for: size)
    var sides: [CGFloat] = []

    for fieldScale in [1.5, 2.1, 3.0] {
      // The reference dimension the artwork is drawn against must not move.
      #expect(PoofLayout.artSide(for: size) == artSide)

      let canvas = PoofLayout.canvasSize(
        for: size,
        fieldScale: fieldScale,
        coversSource: false
      )

      #expect(canvas.width == artSide * CGFloat(fieldScale))
      #expect(canvas.height == canvas.width)
      sides.append(canvas.width)
    }

    // Only the transparent overscan grows.
    #expect(sides[0] < sides[1])
    #expect(sides[1] < sides[2])
  }

  @Test("Invalid geometry remains finite")
  func invalidGeometry() {
    let side = PoofLayout.fieldSide(
      for: CGSize(width: CGFloat.nan, height: CGFloat.infinity),
      fieldScale: PoofConfiguration.standard.fieldScale
    )

    #expect(side.isFinite)
    #expect(
      side == 42 * CGFloat(PoofConfiguration.standard.fieldScale)
    )
  }

  @Test("Smoke covers what a compact cloud would leave to blink out")
  func smokeCoversLargeViews() {
    let icon = CGSize(width: 84, height: 84)
    let card = CGSize(width: 360, height: 560)

    #expect(PoofLayout.coversSource(icon, contentRemoval: .progressive))
    #expect(PoofLayout.coversSource(card, contentRemoval: .progressive))
    #expect(!PoofLayout.coversSource(icon, contentRemoval: .immediate))
    #expect(PoofLayout.coversSource(card, contentRemoval: .immediate))
  }
}
