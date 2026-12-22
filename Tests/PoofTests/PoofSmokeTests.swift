import CoreGraphics
import SwiftUI
import Testing

@testable import Poof

private let smokeSizes = [
  CGSize(width: 20, height: 20),
  CGSize(width: 84, height: 84),
  CGSize(width: 360, height: 72),
  CGSize(width: 48, height: 132),
  CGSize(width: 360, height: 560),
  CGSize(width: 1_200, height: 800),
]

/// Renders only the smoke, in exactly the canvas a removal gives it.
@MainActor
func smokeSnapshot(
  progress: Double,
  size: CGSize,
  seed: UInt64 = 0x504F_4F46,
  style: PoofStyle = .classic,
  contentRemoval: PoofContentRemoval = .progressive,
  palette: PoofPalette = .automatic,
  contrast: ColorSchemeContrast = .standard,
  colorScheme: ColorScheme = .light,
  spread: Double = 0.82,
  reducesMotion: Bool = false,
  reducesTransparency: Bool = false,
  renderScale: Double = 1
) -> PixelSnapshot? {
  let configuration = PoofConfiguration(
    spread: spread,
    fieldScale: 1.5,
    seed: seed
  )
  let canvas = PoofLayout.canvasSize(
    for: size,
    fieldScale: configuration.fieldScale,
    coversSource: true
  )
  let content = PoofRemovalCanvas(
    progress: progress,
    style: style,
    contentRemoval: contentRemoval,
    configuration: configuration,
    seed: seed,
    palette: PoofResolvedPalette(contrast: contrast, palette: palette),
    reducesMotion: reducesMotion,
    reducesTransparency: reducesTransparency,
    sourceSize: size
  )
  .environment(\.colorScheme, colorScheme)
  .frame(width: canvas.width.rounded(.up), height: canvas.height.rounded(.up))
  let renderer = ImageRenderer(content: content)
  renderer.scale = renderScale

  return renderer.cgImage.map(PixelSnapshot.init)
}

@MainActor
@Suite("Covering smoke")
struct PoofSmokeTests {
  @Test("Dense puffs leave no part of the view bare", arguments: smokeSizes)
  func densePoseCoversBounds(size: CGSize) {
    // The view goes when this pose arrives. A gap would show it blinking out.
    for seed in UInt64(0)..<6 {
      let smoke = PoofSmoke(size: size, seed: seed)
      let paths = smoke.puffs.map { ($0, smoke.path(for: $0)) }
      let step = max(size.width, size.height) / 60
      var bare: CGPoint?

      for y in stride(from: -size.height / 2, through: size.height / 2, by: step) {
        for x in stride(from: -size.width / 2, through: size.width / 2, by: step) {
          let point = CGPoint(x: x, y: y)
          let isCovered = paths.contains { puff, path in
            let distance = hypot(puff.center.x - x, puff.center.y - y)
            return distance < puff.diameter * PoofSmoke.coveredRadius * 0.9
              || (distance < puff.diameter * 0.6 && path.contains(point))
          }

          if !isCovered {
            bare = point
          }
        }
      }

      #expect(bare == nil, "seed \(seed), \(size)")
    }
  }

  @Test("A larger view gets more puffs, not stretched ones")
  func puffsKeepTheirGrain() {
    let icon = PoofSmoke(size: CGSize(width: 84, height: 84), seed: 1)
    let card = PoofSmoke(size: CGSize(width: 360, height: 560), seed: 1)
    let iconPuff = icon.puffs.map(\.diameter).max() ?? 0
    let cardPuff = card.puffs.map(\.diameter).max() ?? 0
    let sideRatio = (360.0 * 560).squareRoot() / 84

    #expect(card.puffs.count > icon.puffs.count * 2)
    #expect(cardPuff / iconPuff < sideRatio * 0.7)

    for puff in card.puffs.prefix(20) {
      let bounds = card.path(for: puff).boundingRect
      #expect((0.85...1.18).contains(bounds.width / bounds.height))
    }
  }

  @Test("The number of puffs stays bounded")
  func boundedWork() {
    for size in [
      CGSize(width: 4_000, height: 44),
      CGSize(width: 2_560, height: 1_440),
      CGSize(width: 6_000, height: 4_000),
    ] {
      let smoke = PoofSmoke(size: size, seed: 1)

      #expect((40...450).contains(smoke.puffs.count), "\(size)")
    }
  }

  @Test("Invalid sizes draw nothing")
  func invalidSizes() {
    for size in [
      CGSize.zero,
      CGSize(width: -10, height: 40),
      CGSize(width: CGFloat.nan, height: 40),
      CGSize(width: 40, height: CGFloat.infinity),
    ] {
      #expect(PoofSmoke(size: size, seed: 1).puffs.isEmpty)
      #expect(PoofSmoke.artSide(for: size).isFinite)
    }
  }

  @Test("Ringlets are what remains of the wisps")
  func breakupThinsOut() {
    for size in smokeSizes.dropFirst() {
      for style in [PoofStyle.classic, .bloom, .snap] {
        let smoke = PoofSmoke(size: size, seed: 3)
        let frames = PoofSimulation.makeFrameSet(
          configuration: .standard,
          style: style,
          variationSeed: 3
        )
        let glyphs = [PoofPose.wisps, .ringlets].map {
          smoke.breakupGlyphs(
            frames.glyphs(for: $0),
            pose: $0,
            style: style,
            spread: PoofConfiguration.standard.spread
          )
        }

        #expect(glyphs[0].count > glyphs[1].count)
        #expect(!glyphs[1].isEmpty)

        for (wisp, ringlet) in zip(glyphs[0], glyphs[1]) {
          // The same puff, a little nearer the middle.
          let moved =
            hypot(wisp.x - ringlet.x, wisp.y - ringlet.y) * smoke.artSide
          #expect(moved <= hypot(size.width, size.height) * 0.05)
        }
      }
    }
  }

  @Test("Smoke stays inside the canvas it is given", arguments: smokeSizes)
  func smokeIsNotClipped(size: CGSize) throws {
    for seed in UInt64(1)...3 {
      for progress in [0.10, 0.30, 0.50, 0.70, 0.90] {
        let image = try #require(
          smokeSnapshot(
            progress: progress,
            size: size,
            seed: seed,
            contentRemoval: seed == 2 ? .immediate : .progressive,
            spread: seed == 3 ? 1.10 : 0.82
          )
        )
        var edge: UInt8 = 0

        for x in 0..<image.width {
          edge = max(
            edge,
            image.pixels[x * 4 + 3],
            image.pixels[((image.height - 1) * image.width + x) * 4 + 3]
          )
        }
        for y in 0..<image.height {
          edge = max(
            edge,
            image.pixels[y * image.width * 4 + 3],
            image.pixels[((y + 1) * image.width - 1) * 4 + 3]
          )
        }

        // The last trace of a blurred shadow is allowed to fade out here.
        #expect(edge <= 3, "\(size), seed \(seed), progress \(progress)")
      }
    }
  }

  @Test("Each covering pose is held, then swapped")
  func posesAreHeld() throws {
    let size = CGSize(width: 180, height: 240)
    var previous: PixelSnapshot?

    for index in 0..<5 {
      let start = Double(index) / 5
      let beginning = try #require(
        smokeSnapshot(progress: start + 0.001, size: size)
      )
      let end = try #require(
        smokeSnapshot(progress: start + 0.199, size: size)
      )

      #expect(beginning.statistics.alphaTotal > 0)
      #expect(beginning.normalizedDifference(from: end) < 0.01)

      if let previous {
        #expect(beginning.normalizedDifference(from: previous) > 0.01)
      }

      previous = end
    }

    for progress in [0.0, 1.0] {
      let image = try #require(smokeSnapshot(progress: progress, size: size))
      #expect(image.statistics.alphaTotal == 0)
    }
  }

  @Test("Appearance and display scale leave the smoke alone")
  func smokeIsAppearanceIndependent() throws {
    let size = CGSize(width: 180, height: 240)

    for progress in [0.10, 0.30, 0.50, 0.70, 0.90] {
      let light = try #require(smokeSnapshot(progress: progress, size: size))
      let dark = try #require(
        smokeSnapshot(progress: progress, size: size, colorScheme: .dark)
      )
      let sharp = try #require(
        smokeSnapshot(progress: progress, size: size, renderScale: 2)
      )

      #expect(light.normalizedDifference(from: dark) < 0.001)
      #expect(
        abs(
          Double(sharp.statistics.alphaTotal) / 4
            / Double(light.statistics.alphaTotal) - 1
        ) < 0.03
      )
    }
  }

  @Test("A seed repeats its smoke and another one varies it")
  func seedsRepeatAndVary() throws {
    let size = CGSize(width: 180, height: 240)

    for progress in [0.10, 0.50, 0.90] {
      let first = try #require(
        smokeSnapshot(progress: progress, size: size, seed: 0x1111)
      )
      let repeated = try #require(
        smokeSnapshot(progress: progress, size: size, seed: 0x1111)
      )
      let varied = try #require(
        smokeSnapshot(progress: progress, size: size, seed: 0x2222)
      )

      #expect(first.normalizedDifference(from: repeated) < 0.001)
      #expect(first.normalizedDifference(from: varied) > 0.01)
    }
  }

  @Test("Accessibility settings reach the covering smoke")
  func accessibility() throws {
    let size = CGSize(width: 180, height: 240)

    for progress in [0.10, 0.30, 0.50, 0.70, 0.90] {
      let still = try #require(
        smokeSnapshot(progress: progress, size: size, reducesMotion: true)
      )
      let standard = try #require(
        smokeSnapshot(progress: progress, size: size)
      )
      let solid = try #require(
        smokeSnapshot(
          progress: progress,
          size: size,
          reducesTransparency: true
        )
      )
      let contrast = try #require(
        smokeSnapshot(
          progress: progress,
          size: size,
          contrast: .increased,
          reducesTransparency: true
        )
      )

      #expect(still.statistics.alphaTotal == 0)
      // No shadow around the smoke.
      #expect(solid.statistics.alphaTotal < standard.statistics.alphaTotal)
      #expect(contrast.normalizedDifference(from: solid) > 0.001)
    }
  }

  @Test("A translucent palette still hides the view")
  func translucentPaletteCoversSource() throws {
    let image = try #require(
      smokeSnapshot(
        progress: 0.10,
        size: CGSize(width: 180, height: 240),
        palette: PoofPalette(colors: [.green.opacity(0.4)])
      )
    )
    let center = (image.height / 2 * image.width + image.width / 2) * 4

    #expect(image.pixels[center + 3] == 255)
  }
}
