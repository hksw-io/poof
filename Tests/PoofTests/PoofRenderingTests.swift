import CoreGraphics
import SwiftUI
import Testing

@testable import Poof

private let allPoofStyles: [PoofStyle] = [
  .classic,
  .bloom,
  .snap,
]

@MainActor
@Suite("SwiftUI rendering")
struct PoofRenderingTests {
  @Test("Public effect renders a pose")
  func publicEffectRenders() throws {
    let content = PoofEffect(
      progress: 0.50,
      configuration: PoofConfiguration(seed: 0x504F_4F46)
    )
    .frame(width: 84, height: 84)
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = ProposedViewSize(width: 84, height: 84)
    renderer.scale = 1

    let image = try #require(renderer.cgImage)
    #expect(PixelSnapshot(image: image).statistics.alphaTotal > 0)
  }

  @Test("Public styled effect renders")
  func publicStyledEffectRenders() throws {
    for style in allPoofStyles {
      let content = PoofEffect(
        progress: 0.50,
        style: style,
        configuration: PoofConfiguration(seed: 0x504F_4F46)
      )
      .frame(width: 84, height: 84)
      let renderer = ImageRenderer(content: content)
      renderer.proposedSize = ProposedViewSize(width: 84, height: 84)
      renderer.scale = 1

      let image = try #require(renderer.cgImage)
      #expect(PixelSnapshot(image: image).statistics.alphaTotal > 0)
    }
  }

  @Test("Every public style renders all five poses")
  func publicStylesRenderEveryPose() throws {
    let progresses = [0.1, 0.3, 0.5, 0.7, 0.9]

    for style in allPoofStyles {
      for progress in progresses {
        let image = try #require(
          snapshot(progress: progress, style: style)
        )

        #expect(image.statistics.alphaTotal > 0)
        #expect(image.statistics.bounds != nil)
      }
    }
  }

  @Test("The endpoint frames are transparent")
  func endpointsAreTransparent() throws {
    for style in allPoofStyles {
      let first = try #require(snapshot(progress: 0, style: style))
      let last = try #require(snapshot(progress: 1, style: style))
      #expect(first.statistics.alphaTotal == 0)
      #expect(last.statistics.alphaTotal == 0)
    }
  }

  @Test("The progressive cover expands evenly without replacing puffs")
  func progressiveCoverExpandsEvenly() throws {
    let renderScale = 3.0

    for style in allPoofStyles {
      let masks = try [0.199_999, 0.200_001, 0.400_001].map {
        progress in
        AlphaMask(
          snapshot: try #require(
            progressiveSmokeSnapshot(
              progress: progress,
              style: style,
              renderScale: renderScale
            )
          )
        )
      }
      var areaGrowths: [Double] = []

      for (previous, current) in zip(masks, masks.dropFirst()) {
        let intersection = previous.intersectionCount(with: current)
        let retention = Double(intersection) / Double(previous.count)
        let areaGrowth = Double(current.count) / Double(previous.count)
        let centroidMovement =
          hypot(
            previous.centroid.x - current.centroid.x,
            previous.centroid.y - current.centroid.y
          ) / renderScale

        areaGrowths.append(areaGrowth)
        #expect(
          retention >= 0.995,
          "\(style) retention: \(retention)"
        )
        #expect(
          areaGrowth > 1,
          "\(style) area growth: \(areaGrowth)"
        )
        #expect(
          centroidMovement <= 3,
          "\(style) centroid movement: \(centroidMovement)"
        )
      }

      #expect(
        (2.5...6.5).contains(areaGrowths[0]),
        "\(style) branch growth: \(areaGrowths[0])"
      )
      #expect(
        (1.1...1.5).contains(areaGrowths[1]),
        "\(style) final growth: \(areaGrowths[1])"
      )
      #expect(
        areaGrowths[0] > areaGrowths[1],
        "\(style) area growths: \(areaGrowths)"
      )
    }
  }

  @Test("Progressive smoke consumes a chromatic source in coherent stages")
  func progressiveSmokeConsumesSource() throws {
    let progresses = [0.10, 0.30, 0.50, 0.70, 0.90]

    for style in allPoofStyles {
      for colorScheme in [ColorScheme.light, .dark] {
        let frames = try #require(
          progressiveTransitionSnapshots(
            progresses: [0] + progresses,
            style: style,
            colorScheme: colorScheme,
            variationSeed: 0x1111
          )
        )
        expectGradualSourceRemoval(frames)
      }

      let accessibleFrames = try #require(
        progressiveTransitionSnapshots(
          progresses: [0] + progresses,
          style: style,
          contrast: .increased,
          reducesTransparency: true,
          renderScale: 3,
          variationSeed: 0x2222
        )
      )

      expectGradualSourceRemoval(accessibleFrames)

      for size in [
        CGSize(width: 132, height: 48),
        CGSize(width: 48, height: 132),
      ] {
        let rectangularFrames = try #require(
          progressiveTransitionSnapshots(
            progresses: [0] + progresses,
            style: style,
            width: size.width,
            height: size.height,
            variationSeed: 0x3333
          )
        )

        expectGradualSourceRemoval(rectangularFrames)
      }
    }
  }

  @Test("Smoke never exposes source pixels covered by an earlier pose")
  func progressiveCoverageNeverRegresses() throws {
    let sourceColors = [
      Color(.sRGB, red: 0.04, green: 0.24, blue: 1),
      Color(.sRGB, red: 1, green: 0.04, blue: 0.08),
    ]

    for style in allPoofStyles {
      let blue = try #require(
        progressiveTransitionSnapshots(
          progresses: [0.10, 0.30, 0.50],
          style: style,
          renderScale: 3,
          variationSeed: 0x504F_4F46,
          sourceColor: sourceColors[0]
        )
      )
      let red = try #require(
        progressiveTransitionSnapshots(
          progresses: [0.10, 0.30, 0.50],
          style: style,
          renderScale: 3,
          variationSeed: 0x504F_4F46,
          sourceColor: sourceColors[1]
        )
      )

      for index in blue.indices.dropFirst() {
        #expect(
          blue[index].sourceExposureReappearanceCount(
            comparedWith: red[index],
            over: blue[index - 1],
            previousAlternate: red[index - 1]
          ) == 0,
          "\(style), pose index \(index)"
        )
      }
    }
  }

  @Test("Each pose is held without interpolation")
  func hardPoseIntervals() throws {
    let intervals: [(Double, Double)] = [
      (0.01, 0.19),
      (0.21, 0.39),
      (0.41, 0.59),
      (0.61, 0.79),
      (0.81, 0.99),
    ]

    for style in allPoofStyles {
      for interval in intervals {
        let beginning = try #require(
          snapshot(
            progress: interval.0,
            style: style,
            reducesTransparency: true
          )
        )
        let end = try #require(
          snapshot(
            progress: interval.1,
            style: style,
            reducesTransparency: true
          )
        )

        #expect(beginning.normalizedDifference(from: end) < 0.01)
        #expect(beginning.statistics.bounds == end.statistics.bounds)
      }
    }
  }

  @Test("Later poses lose mass and contract")
  func laterPosesContract() throws {
    let puffs = try #require(snapshot(progress: 0.50))
    let wisps = try #require(snapshot(progress: 0.70))
    let ringlets = try #require(snapshot(progress: 0.90))
    let puffsBounds = try #require(puffs.statistics.bounds)
    let wispsBounds = try #require(wisps.statistics.bounds)
    let ringletsBounds = try #require(ringlets.statistics.bounds)

    #expect(puffs.statistics.alphaTotal > wisps.statistics.alphaTotal)
    #expect(wisps.statistics.alphaTotal > ringlets.statistics.alphaTotal)
    #expect(puffsBounds.area > wispsBounds.area)
    #expect(wispsBounds.area > ringletsBounds.area)
    #expect(puffsBounds.width > ringletsBounds.width)
    #expect(puffsBounds.height > ringletsBounds.height)
  }

  @Test("Resting content keeps what falls outside its bounds")
  func progressiveRemovalKeepsRestingContentUnclipped() throws {
    // SwiftUI evaluates a transition's body in the identity phase, so anything
    // that clips the source clips every view that merely carries the
    // transition: its shadow, its glow, and whatever else it draws outside.
    let cellSide = 200.0
    let sourceSide = 84.0

    func overflowAlpha(atProgress progress: Double) throws -> UInt64 {
      let content = Color.blue
        .frame(width: sourceSide, height: sourceSide)
        .overlay {
          Circle()
            .fill(Color.green)
            .frame(width: 40, height: 40)
            .offset(x: 82)
        }
        .modifier(
          PoofProgressModifier(
            progress: progress,
            style: .classic,
            contentRemoval: .progressive,
            configuration: .standard,
            seed: 1,
            palette: PoofResolvedPalette(contrast: .standard),
            reducesMotion: false,
            reducesTransparency: true,
            isRemoving: progress > 0
          )
        )
        .frame(width: cellSide, height: cellSide)
      let renderer = ImageRenderer(content: content)
      renderer.proposedSize = ProposedViewSize(
        width: cellSide,
        height: cellSide
      )
      renderer.scale = 1

      let image = try #require(renderer.cgImage)
      let snapshot = PixelSnapshot(image: image)
      // To the right of the source's bounds and of any smoke around them.
      let firstColumn = Int((cellSide + sourceSide) / 2) + 30
      var total: UInt64 = 0

      for row in 0..<snapshot.height {
        for column in firstColumn..<snapshot.width {
          total += UInt64(
            snapshot.pixels[(row * snapshot.width + column) * 4 + 3]
          )
        }
      }

      return total
    }

    let resting = try overflowAlpha(atProgress: 0)

    #expect(resting > 0)
    // It leaves with the source, not a pose ahead of it.
    #expect(try overflowAlpha(atProgress: 0.10) == resting)
    #expect(try overflowAlpha(atProgress: 0.30) == resting)
    #expect(try overflowAlpha(atProgress: 0.50) == 0)
  }

  @Test("Progressive breakup carries on at the covered scale")
  func progressiveBreakupKeepsCoveredScale() throws {
    // The cover tracks the laid-out bounds while the authored poses are drawn
    // against artSide, which is clamped to 42...160. Handed over untouched,
    // the smoke collapses in a single frame, and the collapse grows without
    // bound once the source passes the clamp.
    let sizes = [
      CGSize(width: 84, height: 84),
      CGSize(width: 132, height: 48),
      CGSize(width: 300, height: 300),
    ]

    for size in sizes {
      let covered = try #require(
        progressiveSmokeSnapshot(
          progress: 0.50,
          style: .classic,
          renderScale: 1,
          sourceSize: size
        )
      )
      let breakup = try #require(
        progressiveSmokeSnapshot(
          progress: 0.70,
          style: .classic,
          renderScale: 1,
          sourceSize: size
        )
      )
      let coveredBounds = try #require(covered.statistics.bounds)
      let breakupBounds = try #require(breakup.statistics.bounds)
      let ratio =
        Double(max(breakupBounds.width, breakupBounds.height))
        / Double(max(coveredBounds.width, coveredBounds.height))

      #expect(
        (0.55...1.05).contains(ratio),
        """
        \(size.width)×\(size.height): cover \
        \(coveredBounds.width)×\(coveredBounds.height), breakup \
        \(breakupBounds.width)×\(breakupBounds.height), ratio \(ratio)
        """
      )
    }
  }

  @Test("Later poses lose mass at every particle count")
  func laterPosesContractAtEveryParticleCount() throws {
    // The measured size calibration addresses the descriptor tables, which the
    // breakup poses stretch or repeat to reach `particleCount`. Keyed on the
    // glyph slot instead, the small and large descriptor families separate
    // only at the default 28, and the sparse pose can out-weigh the dense one.
    for particleCount in [12, 14, 28, 64] {
      let puffs = try #require(
        snapshot(progress: 0.50, particleCount: particleCount)
      )
      let wisps = try #require(
        snapshot(progress: 0.70, particleCount: particleCount)
      )
      let ringlets = try #require(
        snapshot(progress: 0.90, particleCount: particleCount)
      )

      #expect(
        puffs.statistics.alphaTotal > wisps.statistics.alphaTotal,
        """
        \(particleCount) particles: puffs \(puffs.statistics.alphaTotal), \
        wisps \(wisps.statistics.alphaTotal)
        """
      )
      #expect(
        wisps.statistics.alphaTotal > ringlets.statistics.alphaTotal,
        """
        \(particleCount) particles: wisps \(wisps.statistics.alphaTotal), \
        ringlets \(ringlets.statistics.alphaTotal)
        """
      )
    }
  }

  @Test("Descriptor selection survives every particle count")
  func descriptorIndexStaysInsideItsTable() {
    for particleCount in [12, 14, 24, 28, 41, 64] {
      let configuration = PoofConfiguration(particleCount: particleCount)

      for pose in [PoofPose.puffs, .wisps, .ringlets] {
        let referenceCount = PoofSimulation.breakupReferences(for: pose).count
        let count = PoofSimulation.glyphCount(
          for: pose,
          configuration: configuration
        )
        let indices = (0..<count).map { index in
          PoofSimulation.descriptorIndex(
            at: index,
            pose: pose,
            configuration: configuration
          )
        }

        #expect(indices.allSatisfy { (0..<referenceCount).contains($0) })
        // Fewer slots than descriptors must sample distinct descriptors, so
        // thinning the pose never draws the same measured shape twice.
        if count <= referenceCount {
          #expect(Set(indices).count == count)
        }
      }
    }
  }

  @Test("Light and dark appearances use identical style palettes")
  func lightAndDarkArtMatches() throws {
    for style in allPoofStyles {
      let light = try #require(
        snapshot(
          progress: 0.30,
          style: style,
          colorScheme: .light
        )
      )
      let dark = try #require(
        snapshot(
          progress: 0.30,
          style: style,
          colorScheme: .dark
        )
      )

      #expect(light.normalizedDifference(from: dark) < 0.005)
      #expect(light.statistics.bounds == dark.statistics.bounds)
    }
  }

  @Test("Default palette is grayscale for every style")
  func automaticPalette() throws {
    for style in allPoofStyles {
      let neutral = try #require(
        snapshot(
          progress: 0.30,
          style: style,
          reducesTransparency: true
        )
      )

      #expect(neutral.chromaticPixelCount == 0)
    }
  }

  @Test("Built-in palettes apply to every style")
  func builtInPalettes() throws {
    for style in allPoofStyles {
      let pastel = try #require(
        snapshot(
          progress: 0.30,
          style: style,
          palette: .pastel,
          reducesTransparency: true
        )
      )
      let monochrome = try #require(
        snapshot(
          progress: 0.30,
          style: style,
          palette: .monochrome,
          reducesTransparency: true
        )
      )

      #expect(pastel.chromaticPixelCount > 100)
      #expect(monochrome.chromaticPixelCount == 0)
    }
  }

  @Test("Custom fill colors work across styles and appearance")
  func customPalette() throws {
    let palette = PoofPalette(
      colors: [
        Color(red: 0.98, green: 0.45, blue: 0.32),
        Color(red: 0.35, green: 0.78, blue: 0.95),
      ]
    )
    for style in allPoofStyles {
      let light = try #require(
        snapshot(
          progress: 0.40,
          style: style,
          palette: palette,
          colorScheme: .light,
          reducesTransparency: true
        )
      )
      let repeated = try #require(
        snapshot(
          progress: 0.40,
          style: style,
          palette: palette,
          colorScheme: .light,
          reducesTransparency: true
        )
      )
      let dark = try #require(
        snapshot(
          progress: 0.40,
          style: style,
          palette: palette,
          colorScheme: .dark,
          reducesTransparency: true
        )
      )

      #expect(light.normalizedDifference(from: repeated) < 0.0001)
      #expect(light.normalizedDifference(from: dark) < 0.005)
      #expect(light.chromaticPixelCount > 100)
    }
  }

  @Test("Canvas waits for its precomputed frame set")
  func canvasWaitsForFrameSet() throws {
    let waiting = try #require(
      snapshot(progress: 0.50, variationSeed: nil)
    )
    let ready = try #require(
      snapshot(progress: 0.50, variationSeed: 0x504F_4F46)
    )

    #expect(waiting.statistics.alphaTotal == 0)
    #expect(ready.statistics.alphaTotal > 0)
  }

  @Test("A playback resolves one coherent variation seed")
  func playbackSeedResolution() {
    let randomSeed: UInt64 = 0x1234
    let configuration = PoofConfiguration()
    var randomSeedCalls = 0
    let frameSet = PoofPlayback.makeFrameSet(
      for: configuration,
      style: .snap
    ) {
      randomSeedCalls += 1
      return randomSeed
    }
    let expected = PoofSimulation.makeFrameSet(
      configuration: configuration,
      style: .snap,
      variationSeed: randomSeed
    )

    #expect(randomSeedCalls == 1)
    #expect(frameSet.style == .snap)
    for pose in PoofPose.allCases {
      #expect(frameSet.glyphs(for: pose) == expected.glyphs(for: pose))
    }

    let seededConfiguration = PoofConfiguration(seed: 0xCAFE_BABE)
    let seededFrameSet = PoofPlayback.makeFrameSet(
      for: seededConfiguration
    ) {
      randomSeedCalls += 1
      return randomSeed
    }
    let seededExpected = PoofSimulation.makeFrameSet(
      configuration: seededConfiguration,
      variationSeed: 0xCAFE_BABE
    )

    #expect(randomSeedCalls == 1)
    for pose in PoofPose.allCases {
      #expect(
        seededFrameSet.glyphs(for: pose)
          == seededExpected.glyphs(for: pose)
      )
    }
  }

  @Test("Reduce Motion removes spatial drawing")
  func reduceMotionIsBlank() throws {
    for style in allPoofStyles {
      let image = try #require(
        snapshot(
          progress: 0.50,
          style: style,
          reducesMotion: true
        )
      )

      #expect(image.statistics.alphaTotal == 0)
      #expect(image.statistics.bounds == nil)
    }
  }

  @Test("Reduce Transparency removes haze and strengthens smoke")
  func reduceTransparency() throws {
    for style in allPoofStyles {
      let standard = try #require(
        snapshot(
          progress: 0.60,
          style: style
        )
      )
      let reduced = try #require(
        snapshot(
          progress: 0.60,
          style: style,
          reducesTransparency: true
        )
      )

      #expect(standard.pixels != reduced.pixels)
      #expect(
        reduced.statistics.lowAlphaPixelCount
          < standard.statistics.lowAlphaPixelCount
      )
      #expect(
        reduced.statistics.averageVisibleAlpha
          > standard.statistics.averageVisibleAlpha
      )
    }
  }

  @Test("Increased Contrast darkens edge detail")
  func increasedContrast() throws {
    for style in allPoofStyles {
      let standard = try #require(
        snapshot(
          progress: 0.40,
          style: style,
          contrast: .standard
        )
      )
      let increased = try #require(
        snapshot(
          progress: 0.40,
          style: style,
          contrast: .increased
        )
      )

      #expect(standard.pixels != increased.pixels)
      #expect(
        increased.statistics.averageLuminance
          < standard.statistics.averageLuminance
      )
    }
  }

  @Test("Doubling the art size doubles its bounds")
  func artScalesFrom42To84Points() throws {
    let small = try #require(
      snapshot(progress: 0.50, width: 42, height: 42)
    )
    let large = try #require(
      snapshot(progress: 0.50, width: 84, height: 84)
    )
    let smallBounds = try #require(small.statistics.bounds)
    let largeBounds = try #require(large.statistics.bounds)

    #expect(large.width == small.width * 2)
    #expect(large.height == small.height * 2)
    #expect(
      abs(Double(largeBounds.width) / Double(smallBounds.width) - 2)
        < 0.12
    )
    #expect(
      abs(Double(largeBounds.height) / Double(smallBounds.height) - 2)
        < 0.12
    )

    let alphaScale =
      Double(large.statistics.alphaTotal)
      / Double(small.statistics.alphaTotal)
    #expect(alphaScale > 3.6)
    #expect(alphaScale < 4.4)
  }

  @Test("Display scale preserves point geometry")
  func displayScalePreservesGeometry() throws {
    for style in allPoofStyles {
      let oneX = try #require(
        snapshot(
          progress: 0.50,
          style: style,
          width: 42,
          height: 42,
          renderScale: 1
        )
      )
      let threeX = try #require(
        snapshot(
          progress: 0.50,
          style: style,
          width: 42,
          height: 42,
          renderScale: 3
        )
      )
      let oneXBounds = try #require(oneX.statistics.bounds)
      let threeXBounds = try #require(threeX.statistics.bounds)

      #expect(threeX.width == oneX.width * 3)
      #expect(threeX.height == oneX.height * 3)
      #expect(
        abs(Double(threeXBounds.width) / Double(oneXBounds.width) - 3)
          < 0.15
      )
      #expect(
        abs(Double(threeXBounds.height) / Double(oneXBounds.height) - 3)
          < 0.15
      )
    }
  }

  @Test("Field scale adds padding without scaling the art")
  func fieldScaleOnlyAddsPadding() throws {
    for style in allPoofStyles {
      let compactField = try #require(
        snapshot(
          progress: 0.50,
          style: style,
          width: 63,
          height: 63,
          artScale: 1.5
        )
      )
      let wideField = try #require(
        snapshot(
          progress: 0.50,
          style: style,
          width: 126,
          height: 126,
          artScale: 3
        )
      )
      let compactBounds = try #require(compactField.statistics.bounds)
      let wideBounds = try #require(wideField.statistics.bounds)

      #expect(wideField.width == compactField.width * 2)
      #expect(wideField.height == compactField.height * 2)
      #expect(abs(wideBounds.width - compactBounds.width) <= 2)
      #expect(abs(wideBounds.height - compactBounds.height) <= 2)

      let alphaRatio =
        Double(wideField.statistics.alphaTotal)
        / Double(compactField.statistics.alphaTotal)
      #expect(alphaRatio > 0.92)
      #expect(alphaRatio < 1.08)
    }
  }

  @Test("Modern styles produce visibly distinct smoke")
  func stylesAreDistinct() throws {
    for progress in [0.30, 0.50, 0.70] {
      let snapshots = try allPoofStyles.map { style in
        try #require(
          snapshot(
            progress: progress,
            style: style,
            reducesTransparency: true
          )
        )
      }

      for firstIndex in snapshots.indices {
        for secondIndex in snapshots.indices
        where secondIndex > firstIndex {
          let first = snapshots[firstIndex]
          let second = snapshots[secondIndex]

          #expect(first.pixels != second.pixels)
          #expect(first.normalizedDifference(from: second) > 0.025)
        }
      }
    }
  }

  @Test("Standalone effects keep artwork inside their canvas")
  func standaloneEffectsAvoidClipping() throws {
    for style in allPoofStyles {
      for progress in [0.10, 0.30, 0.50, 0.70, 0.90] {
        for reducesTransparency in [false, true] {
          let image = try #require(
            snapshot(
              progress: progress,
              style: style,
              reducesTransparency: reducesTransparency,
              renderScale: 2
            )
          )
          let bounds = try #require(image.statistics.bounds)

          #expect(bounds.minimumX > 0)
          #expect(bounds.minimumY > 0)
          #expect(bounds.maximumX < image.width - 1)
          #expect(bounds.maximumY < image.height - 1)
        }
      }
    }
  }

  @Test("Variation seeds make small stable changes")
  func seedVariation() throws {
    let first = try #require(
      snapshot(progress: 0.50, variationSeed: 0x1111)
    )
    let repeated = try #require(
      snapshot(progress: 0.50, variationSeed: 0x1111)
    )
    let second = try #require(
      snapshot(progress: 0.50, variationSeed: 0x2222)
    )
    let firstBounds = try #require(first.statistics.bounds)
    let repeatedBounds = try #require(repeated.statistics.bounds)
    let secondBounds = try #require(second.statistics.bounds)

    #expect(first.normalizedDifference(from: repeated) < 0.002)
    #expect(firstBounds == repeatedBounds)
    #expect(first.pixels != second.pixels)
    #expect(abs(firstBounds.width - secondBounds.width) <= 4)
    #expect(abs(firstBounds.height - secondBounds.height) <= 4)

    let alphaRatio =
      Double(second.statistics.alphaTotal)
      / Double(first.statistics.alphaTotal)
    #expect(alphaRatio > 0.88)
    #expect(alphaRatio < 1.12)
    #expect(first.normalizedDifference(from: second) < 0.08)
  }

  @Test("Spread widens the breakup poses and leaves the openings alone")
  func spreadWidensBreakup() throws {
    // Every other rendering test runs at the default 0.82, which is exactly
    // referenceSpread, so the spread scale is always one and hard-coding it
    // would fail nothing at all.
    var breakupWidths: [Int] = []

    for spread in [0.55, 0.82, 1.10] {
      let openings = try #require(
        snapshot(progress: 0.10, spread: spread)
      )
      let defaultOpenings = try #require(snapshot(progress: 0.10))
      let breakup = try #require(
        snapshot(progress: 0.70, spread: spread)
      )

      // The opening silhouettes are authored, not spread-derived.
      #expect(openings.pixels == defaultOpenings.pixels)

      breakupWidths.append(
        try #require(breakup.statistics.bounds).width
      )
    }

    #expect(breakupWidths[0] < breakupWidths[1], "\(breakupWidths)")
    #expect(breakupWidths[1] < breakupWidths[2], "\(breakupWidths)")
  }

  @Test("Spread reaches the simulation as a scale on breakup positions")
  func spreadScalesBreakupDescriptors() {
    func meanRadius(spread: Double) -> Double {
      let configuration = PoofConfiguration(
        spread: spread,
        seed: 0x504F_4F46
      )
      var total = 0.0
      var count = 0

      for pose in [PoofPose.puffs, .wisps, .ringlets] {
        for index
          in 0..<PoofSimulation.glyphCount(
            for: pose,
            configuration: configuration
          )
        {
          guard
            let glyph = PoofSimulation.glyph(
              at: index,
              pose: pose,
              configuration: configuration,
              variationSeed: 0x504F_4F46
            )
          else { continue }

          total += (glyph.x * glyph.x + glyph.y * glyph.y).squareRoot()
          count += 1
        }
      }

      return count == 0 ? 0 : total / Double(count)
    }

    let narrow = meanRadius(spread: 0.55)
    let standard = meanRadius(spread: 0.82)
    let wide = meanRadius(spread: 1.10)

    #expect(narrow < standard)
    #expect(standard < wide)
  }

  @Test("The silhouette contracts across the sequence")
  func silhouetteContracts() throws {
    // Measured from the originals: width and alpha mass fall monotonically,
    // but height does not. The second frame is fractionally taller than the
    // first, and the reference envelope records that, so asserting monotone
    // height here would contradict both.
    var widths: [Int] = []
    var masses: [UInt64] = []

    for progress in [0.10, 0.30, 0.50, 0.70, 0.90] {
      let image = try #require(snapshot(progress: progress))
      let bounds = try #require(image.statistics.bounds)

      widths.append(bounds.width)
      masses.append(image.statistics.alphaTotal)
    }

    // Non-increasing pose to pose, and clearly smaller end to end. Two
    // neighbors can round to the same pixel width at these sizes without the
    // silhouette having stopped contracting.
    for (previous, current) in zip(widths, widths.dropFirst()) {
      #expect(current <= previous, "widths \(widths)")
    }

    #expect(
      Double(widths[4]) < Double(widths[0]) * 0.75,
      "widths \(widths)"
    )

    for (previous, current) in zip(masses, masses.dropFirst()) {
      #expect(current < previous, "masses \(masses)")
    }
  }

  @Test("Unchanged poses retain their legacy measurement envelopes")
  func legacyMeasurementEnvelope() throws {
    let progresses = [0.1, 0.3, 0.5, 0.7, 0.9]
    let references = LegacyReference.all

    for reference in references {
      var measurements: [LegacyMeasurement] = []

      for (index, progress) in progresses.enumerated() {
        let image = try #require(
          snapshot(
            progress: progress,
            width: Double(reference.size),
            height: Double(reference.size)
          )
        )
        let measurement = try #require(image.legacyMeasurement())
        let expectedBounds = reference.bounds[index]
        let expectedMass = reference.normalizedAlphaMass[index]
        let expectedCentroid = reference.normalizedCentroids[index]
        let centroidTolerance = index == 4 ? 0.030 : 0.025
        let relativeMassTolerance = index == 4 ? 0.15 : 0.10
        let absoluteMassFloor = index == 4 ? 0.008 : 0.012
        let massTolerance = max(
          expectedMass * relativeMassTolerance,
          absoluteMassFloor
        )

        // Every pose is covered now: the second one no longer departs from
        // the measured sequence.
        do {
          #expect(
            abs(measurement.bounds.width - expectedBounds.width)
              <= reference.dimensionTolerance
          )
          #expect(
            abs(measurement.bounds.height - expectedBounds.height)
              <= reference.dimensionTolerance
          )
          #expect(
            abs(measurement.normalizedAlphaMass - expectedMass)
              <= massTolerance
          )
          #expect(
            abs(
              measurement.normalizedCentroid.x
                - expectedCentroid.x
            ) <= centroidTolerance
          )
          #expect(
            abs(
              measurement.normalizedCentroid.y
                - expectedCentroid.y
            ) <= centroidTolerance
          )
          #expect(
            reference.connectedComponentRanges[index].contains(
              measurement.connectedComponentCount
            )
          )
        }

        measurements.append(measurement)
      }

      let openingMass = measurements[0].normalizedAlphaMass
      let measuredRatios = measurements.map {
        $0.normalizedAlphaMass / openingMass
      }

      for (index, ratio) in measuredRatios.enumerated() {

        #expect(
          abs(ratio - LegacyReference.alphaMassRatios[index])
            <= LegacyReference.alphaMassRatioTolerances[index]
        )
      }
    }
  }

  private func expectGradualSourceRemoval(
    _ frames: [PixelSnapshot]
  ) {
    #expect(frames.count == 6)

    guard frames.count == 6 else {
      return
    }

    let sourceCounts = frames.map(\.sourceBluePixelCount)
    let identityCount = sourceCounts[0]

    #expect(identityCount > 0)
    #expect(sourceCounts[1] > identityCount / 5)
    #expect(sourceCounts[1] < identityCount)
    #expect(sourceCounts[2] <= sourceCounts[1])
    #expect(sourceCounts[3] == 0)
    #expect(sourceCounts[4] == 0)
    #expect(sourceCounts[5] == 0)
  }

  private func snapshot(
    progress: Double,
    style: PoofStyle = .classic,
    palette: PoofPalette = .automatic,
    colorScheme: ColorScheme = .light,
    contrast: ColorSchemeContrast = .standard,
    reducesMotion: Bool = false,
    reducesTransparency: Bool = false,
    particleCount: Int = 28,
    spread: Double = 0.82,
    width: Double = 84,
    height: Double = 84,
    renderScale: Double = 1,
    artScale: Double = 1,
    variationSeed: UInt64? = 0x504F_4F46
  ) -> PixelSnapshot? {
    let configuration = PoofConfiguration(
      particleCount: particleCount,
      spread: spread,
      seed: 0x504F_4F46
    )
    let content = PoofCanvas(
      progress: progress,
      palette: PoofResolvedPalette(
        contrast: contrast,
        palette: palette
      ),
      reducesMotion: reducesMotion,
      reducesTransparency: reducesTransparency,
      artScale: artScale,
      frameSet: variationSeed.map { seed in
        PoofSimulation.makeFrameSet(
          configuration: configuration,
          style: style,
          variationSeed: seed
        )
      }
    )
    .environment(\.colorScheme, colorScheme)
    .frame(width: width, height: height)
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = ProposedViewSize(width: width, height: height)
    renderer.scale = renderScale

    guard let image = renderer.cgImage else {
      return nil
    }

    return PixelSnapshot(image: image)
  }

  private func progressiveSmokeSnapshot(
    progress: Double,
    style: PoofStyle,
    renderScale: Double,
    variationSeed: UInt64 = 0x504F_4F46,
    sourceSize: CGSize = CGSize(width: 84, height: 84)
  ) -> PixelSnapshot? {
    smokeSnapshot(
      progress: progress,
      size: sourceSize,
      seed: variationSeed,
      style: style,
      reducesTransparency: true,
      renderScale: renderScale
    )
  }

  private func progressiveTransitionSnapshots(
    progresses: [Double],
    style: PoofStyle = .classic,
    colorScheme: ColorScheme = .light,
    contrast: ColorSchemeContrast = .standard,
    reducesTransparency: Bool = false,
    width: Double = 84,
    height: Double = 84,
    renderScale: Double = 1,
    variationSeed: UInt64 = 0x504F_4F46,
    sourceColor: Color = Color(
      .sRGB,
      red: 0.04,
      green: 0.24,
      blue: 1
    )
  ) -> [PixelSnapshot]? {
    guard progresses.isEmpty == false else {
      return []
    }

    let content = ProgressiveTransitionStrip(
      progresses: progresses,
      style: style,
      contrast: contrast,
      reducesTransparency: reducesTransparency,
      width: width,
      height: height,
      variationSeed: variationSeed,
      sourceColor: sourceColor
    )
    .environment(\.colorScheme, colorScheme)
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = ProposedViewSize(
      width: width * Double(progresses.count),
      height: height
    )
    renderer.scale = renderScale

    guard
      let image = renderer.cgImage,
      image.width.isMultiple(of: progresses.count)
    else {
      return nil
    }

    let cellWidth = image.width / progresses.count

    return progresses.indices.compactMap { index in
      image.cropping(
        to: CGRect(
          x: index * cellWidth,
          y: 0,
          width: cellWidth,
          height: image.height
        )
      ).map(PixelSnapshot.init)
    }
  }
}

private struct ProgressiveTransitionStrip: View {
  let progresses: [Double]
  let style: PoofStyle
  let contrast: ColorSchemeContrast
  let reducesTransparency: Bool
  let width: Double
  let height: Double
  let variationSeed: UInt64
  let sourceColor: Color

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(progresses.enumerated()), id: \.offset) {
        _, progress in
        Rectangle()
          .fill(sourceColor)
          .frame(width: width, height: height)
          .modifier(
            PoofProgressModifier(
              progress: progress,
              style: style,
              contentRemoval: .progressive,
              configuration: PoofConfiguration(seed: variationSeed),
              seed: variationSeed,
              palette: PoofResolvedPalette(contrast: contrast),
              reducesMotion: false,
              reducesTransparency: reducesTransparency,
              isRemoving: progress > 0
            )
          )
          .frame(width: width, height: height)
          .clipped()
      }
    }
  }
}

private struct AlphaMask {
  let width: Int
  let height: Int
  let included: [Bool]
  let count: Int
  let centroid: CGPoint

  init(
    snapshot: PixelSnapshot,
    threshold: UInt8 = 128
  ) {
    width = snapshot.width
    height = snapshot.height
    var included = [Bool](
      repeating: false,
      count: snapshot.width * snapshot.height
    )
    var count = 0
    var weightedX = 0.0
    var weightedY = 0.0

    for pixelIndex in included.indices {
      let isIncluded =
        snapshot.pixels[pixelIndex * 4 + 3] >= threshold
      included[pixelIndex] = isIncluded

      if isIncluded {
        count += 1
        weightedX += Double(pixelIndex % snapshot.width)
        weightedY += Double(pixelIndex / snapshot.width)
      }
    }

    self.included = included
    self.count = count
    centroid =
      if count > 0 {
        CGPoint(
          x: weightedX / Double(count),
          y: weightedY / Double(count)
        )
      } else {
        .zero
      }
  }

  func intersectionCount(with other: AlphaMask) -> Int {
    guard
      width == other.width,
      height == other.height
    else {
      return 0
    }

    return zip(included, other.included).reduce(0) {
      $0 + ($1.0 && $1.1 ? 1 : 0)
    }
  }
}

struct PixelSnapshot {
  let width: Int
  let height: Int
  let pixels: [UInt8]
  let statistics: PixelStatistics

  init(image: CGImage) {
    width = image.width
    height = image.height

    let bytesPerRow = image.width * 4
    var pixels = [UInt8](
      repeating: 0,
      count: bytesPerRow * image.height
    )

    pixels.withUnsafeMutableBytes { buffer in
      let context = CGContext(
        data: buffer.baseAddress,
        width: image.width,
        height: image.height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
      context?.draw(
        image,
        in: CGRect(
          x: 0,
          y: 0,
          width: image.width,
          height: image.height
        )
      )
    }

    self.pixels = pixels
    statistics = PixelStatistics(
      pixels: pixels,
      width: image.width,
      height: image.height
    )
  }

  func normalizedDifference(from other: PixelSnapshot) -> Double {
    guard pixels.count == other.pixels.count else {
      return 1
    }

    let totalDifference = zip(pixels, other.pixels).reduce(0) {
      $0 + abs(Int($1.0) - Int($1.1))
    }
    return Double(totalDifference)
      / Double(pixels.count * Int(UInt8.max))
  }

  var chromaticPixelCount: Int {
    stride(from: 0, to: pixels.count, by: 4).reduce(0) {
      count,
      offset in
      let alpha = pixels[offset + 3]

      guard alpha >= 4 else {
        return count
      }

      let red = Int(pixels[offset])
      let green = Int(pixels[offset + 1])
      let blue = Int(pixels[offset + 2])
      let maximum = max(red, green, blue)
      let minimum = min(red, green, blue)
      return count + (maximum - minimum >= 4 ? 1 : 0)
    }
  }

  var sourceBluePixelCount: Int {
    stride(from: 0, to: pixels.count, by: 4).reduce(0) {
      $0 + (isSourceBluePixel(at: $1) ? 1 : 0)
    }
  }

  func sourceExposureReappearanceCount(
    comparedWith alternate: PixelSnapshot,
    over previous: PixelSnapshot,
    previousAlternate: PixelSnapshot,
    coveredThreshold: Int = 4,
    exposedThreshold: Int = 32
  ) -> Int {
    guard
      pixels.count == alternate.pixels.count,
      pixels.count == previous.pixels.count,
      pixels.count == previousAlternate.pixels.count
    else {
      return .max
    }

    return stride(from: 0, to: pixels.count, by: 4).reduce(0) {
      count,
      offset in
      let currentInfluence = colorDifference(
        at: offset,
        from: alternate
      )
      let previousInfluence = previous.colorDifference(
        at: offset,
        from: previousAlternate
      )

      return count
        + (previousInfluence <= coveredThreshold
          && currentInfluence >= exposedThreshold
          ? 1
          : 0)
    }
  }

  private func colorDifference(
    at offset: Int,
    from other: PixelSnapshot
  ) -> Int {
    (0..<3).reduce(0) { difference, channel in
      max(
        difference,
        abs(
          Int(pixels[offset + channel])
            - Int(other.pixels[offset + channel])
        )
      )
    }
  }

  func legacyMeasurement() -> LegacyMeasurement? {
    let alphaBoundsThreshold: UInt8 = 13
    let alphaMassThreshold: UInt8 = 3
    var minimumX = width
    var minimumY = height
    var maximumX = -1
    var maximumY = -1
    var alphaMass = 0.0
    var weightedX = 0.0
    var weightedY = 0.0

    for offset in stride(from: 0, to: pixels.count, by: 4) {
      let alpha = pixels[offset + 3]
      let pixelIndex = offset / 4
      let x = pixelIndex % width
      let y = pixelIndex / width

      if alpha >= alphaBoundsThreshold {
        minimumX = min(minimumX, x)
        minimumY = min(minimumY, y)
        maximumX = max(maximumX, x)
        maximumY = max(maximumY, y)
      }

      guard alpha >= alphaMassThreshold else {
        continue
      }

      let weight = Double(alpha) / Double(UInt8.max)
      alphaMass += weight
      weightedX += Double(x) * weight
      weightedY += Double(y) * weight
    }

    guard
      alphaMass > 0,
      maximumX >= minimumX,
      maximumY >= minimumY
    else {
      return nil
    }

    return LegacyMeasurement(
      bounds: PixelBounds(
        minimumX: minimumX,
        minimumY: minimumY,
        maximumX: maximumX,
        maximumY: maximumY
      ),
      normalizedAlphaMass: alphaMass / Double(width * height),
      normalizedCentroid: CGPoint(
        x: (weightedX / alphaMass - Double(width) / 2)
          / Double(width),
        y: (weightedY / alphaMass - Double(height) / 2)
          / Double(height)
      ),
      connectedComponentCount: connectedComponentCount(
        luminanceThreshold: 16,
        minimumArea: 4
      )
    )
  }

  private func connectedComponentCount(
    luminanceThreshold: Int,
    minimumArea: Int
  ) -> Int {
    connectedComponentCount(minimumArea: minimumArea) { offset in
      let luminance =
        (2_126 * Int(pixels[offset])
          + 7_152 * Int(pixels[offset + 1])
          + 722 * Int(pixels[offset + 2])) / 10_000
      return luminance >= luminanceThreshold
    }
  }

  private func connectedComponentCount(
    minimumArea: Int,
    includes: (Int) -> Bool
  ) -> Int {
    var included = [Bool](repeating: false, count: width * height)

    for pixelIndex in included.indices {
      let offset = pixelIndex * 4
      included[pixelIndex] = includes(offset)
    }

    var visited = [Bool](repeating: false, count: included.count)
    var componentCount = 0

    for start in included.indices
    where included[start] && visited[start] == false {
      var stack = [start]
      var area = 0
      visited[start] = true

      while let pixelIndex = stack.popLast() {
        area += 1
        let x = pixelIndex % width
        let y = pixelIndex / width

        for deltaY in -1...1 {
          for deltaX in -1...1
          where deltaX != 0 || deltaY != 0 {
            let neighborX = x + deltaX
            let neighborY = y + deltaY

            guard
              (0..<width).contains(neighborX),
              (0..<height).contains(neighborY)
            else {
              continue
            }

            let neighbor = neighborY * width + neighborX
            guard included[neighbor], visited[neighbor] == false else {
              continue
            }

            visited[neighbor] = true
            stack.append(neighbor)
          }
        }
      }

      if area >= minimumArea {
        componentCount += 1
      }
    }

    return componentCount
  }

  private func isSourceBluePixel(at offset: Int) -> Bool {
    let alpha = Int(pixels[offset + 3])
    let red = Int(pixels[offset])
    let green = Int(pixels[offset + 1])
    let blue = Int(pixels[offset + 2])

    return alpha >= 4
      && blue - max(red, green) >= 96
  }
}

struct LegacyMeasurement {
  let bounds: PixelBounds
  let normalizedAlphaMass: Double
  let normalizedCentroid: CGPoint
  let connectedComponentCount: Int
}

private struct LegacyReference {
  static let alphaMassRatios = [
    1.0000,
    0.9175,
    0.6350,
    0.2804,
    0.0886,
  ]

  static let alphaMassRatioTolerances = [
    0.0001,
    0.025,
    0.025,
    0.020,
    0.012,
  ]

  // Numeric envelopes preserve the measured public behavior without storing
  // or deriving artwork from the legacy implementation.
  static let all = [
    LegacyReference(
      size: 42,
      bounds: [
        PixelSize(width: 40, height: 36),
        PixelSize(width: 38, height: 37),
        PixelSize(width: 37, height: 36),
        PixelSize(width: 28, height: 33),
        PixelSize(width: 24, height: 27),
      ],
      normalizedAlphaMass: [
        0.5508,
        0.5048,
        0.3485,
        0.1541,
        0.0489,
      ],
      normalizedCentroids: [
        CGPoint(x: -0.0149, y: -0.0333),
        CGPoint(x: -0.0155, y: -0.0106),
        CGPoint(x: -0.0113, y: -0.0195),
        CGPoint(x: -0.0260, y: -0.0003),
        CGPoint(x: -0.0579, y: -0.0130),
      ],
      // Re-measured from the original frames, which resolve to 1, 1, 4, 14
      // and 10 components at this size. The clusters and wisps ranges used to
      // exclude the originals outright.
      connectedComponentRanges: [
        1...2,
        1...4,
        1...8,
        8...16,
        8...13,
      ],
      dimensionTolerance: 2
    ),
    LegacyReference(
      size: 84,
      bounds: [
        PixelSize(width: 81, height: 73),
        PixelSize(width: 78, height: 74),
        PixelSize(width: 75, height: 73),
        PixelSize(width: 57, height: 68),
        PixelSize(width: 50, height: 56),
      ],
      normalizedAlphaMass: [
        0.5645,
        0.5180,
        0.3589,
        0.1583,
        0.0499,
      ],
      normalizedCentroids: [
        CGPoint(x: -0.0090, y: -0.0274),
        CGPoint(x: -0.0096, y: -0.0045),
        CGPoint(x: -0.0053, y: -0.0134),
        CGPoint(x: -0.0200, y: 0.0058),
        CGPoint(x: -0.0528, y: -0.0062),
      ],
      // The originals resolve to 1, 1, 14, 18 and 13 components at this size.
      connectedComponentRanges: [
        1...2,
        1...4,
        6...15,
        10...19,
        10...14,
      ],
      dimensionTolerance: 3
    ),
    LegacyReference(
      size: 97,
      bounds: [
        PixelSize(width: 95, height: 85),
        PixelSize(width: 91, height: 86),
        PixelSize(width: 88, height: 86),
        PixelSize(width: 67, height: 80),
        PixelSize(width: 58, height: 65),
      ],
      normalizedAlphaMass: [
        0.5783,
        0.5310,
        0.3680,
        0.1625,
        0.0514,
      ],
      normalizedCentroids: [
        CGPoint(x: -0.0082, y: -0.0268),
        CGPoint(x: -0.0088, y: -0.0037),
        CGPoint(x: -0.0046, y: -0.0127),
        CGPoint(x: -0.0196, y: 0.0073),
        CGPoint(x: -0.0524, y: -0.0054),
      ],
      // The originals resolve to 1, 1, 14, 18 and 13 components at this size.
      connectedComponentRanges: [
        1...2,
        1...4,
        8...15,
        13...20,
        11...15,
      ],
      dimensionTolerance: 3
    ),
  ]

  let size: Int
  let bounds: [PixelSize]
  let normalizedAlphaMass: [Double]
  let normalizedCentroids: [CGPoint]
  let connectedComponentRanges: [ClosedRange<Int>]
  let dimensionTolerance: Int
}

struct PixelSize {
  let width: Int
  let height: Int
}

struct PixelStatistics {
  let alphaTotal: UInt64
  let lowAlphaPixelCount: Int
  let averageVisibleAlpha: Double
  let averageLuminance: Double
  let bounds: PixelBounds?

  init(pixels: [UInt8], width: Int, height: Int) {
    var alphaTotal: UInt64 = 0
    var visibleAlphaTotal: UInt64 = 0
    var visiblePixelCount = 0
    var lowAlphaPixelCount = 0
    var luminanceTotal: UInt64 = 0
    var minimumX = width
    var minimumY = height
    var maximumX = -1
    var maximumY = -1

    for offset in stride(from: 0, to: pixels.count, by: 4) {
      let alpha = pixels[offset + 3]
      alphaTotal += UInt64(alpha)

      guard alpha > 8 else {
        continue
      }

      let pixelIndex = offset / 4
      let x = pixelIndex % width
      let y = pixelIndex / width
      minimumX = min(minimumX, x)
      minimumY = min(minimumY, y)
      maximumX = max(maximumX, x)
      maximumY = max(maximumY, y)
      visibleAlphaTotal += UInt64(alpha)
      visiblePixelCount += 1
      luminanceTotal +=
        UInt64(pixels[offset])
        + UInt64(pixels[offset + 1])
        + UInt64(pixels[offset + 2])

      if alpha < 128 {
        lowAlphaPixelCount += 1
      }
    }

    self.alphaTotal = alphaTotal
    self.lowAlphaPixelCount = lowAlphaPixelCount
    averageVisibleAlpha =
      visiblePixelCount == 0
      ? 0
      : Double(visibleAlphaTotal) / Double(visiblePixelCount)
    averageLuminance =
      visiblePixelCount == 0
      ? 0
      : Double(luminanceTotal) / Double(visiblePixelCount * 3)
    bounds =
      maximumX < minimumX || maximumY < minimumY
      ? nil
      : PixelBounds(
        minimumX: minimumX,
        minimumY: minimumY,
        maximumX: maximumX,
        maximumY: maximumY
      )
  }
}

struct PixelBounds: Equatable {
  let minimumX: Int
  let minimumY: Int
  let maximumX: Int
  let maximumY: Int

  var width: Int {
    maximumX - minimumX + 1
  }

  var height: Int {
    maximumY - minimumY + 1
  }

  var area: Int {
    width * height
  }
}
