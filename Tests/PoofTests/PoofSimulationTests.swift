import Foundation
import Testing

@testable import Poof

@Suite("Poof simulation")
struct PoofSimulationTests {
  @Test("Five hard poses occupy consecutive progress intervals")
  func poseBoundaries() {
    let cases: [(progress: Double, expected: PoofPose?)] = [
      (-1, nil),
      (.nan, nil),
      (0, nil),
      (.leastNonzeroMagnitude, .cloud),
      (0.199_999, .cloud),
      (1.0 / 5.0, .clusters),
      (0.399_999, .clusters),
      (2.0 / 5.0, .puffs),
      (0.599_999, .puffs),
      (3.0 / 5.0, .wisps),
      (0.799_999, .wisps),
      (4.0 / 5.0, .ringlets),
      (0.999_999, .ringlets),
      (1, nil),
      (.infinity, nil),
    ]

    for testCase in cases {
      #expect(
        PoofSimulation.pose(for: testCase.progress)
          == testCase.expected
      )
    }
  }

  @Test("Each pose is held for one fifteenth of a second")
  func timing() {
    #expect(PoofPose.allCases.count == 5)
    #expect(PoofSimulation.frameDuration == 1.0 / 15.0)
    #expect(PoofSimulation.duration == 5.0 / 15.0)
    #expect(
      PoofSimulation.duration
        == PoofSimulation.frameDuration
        * Double(PoofPose.allCases.count)
    )
  }

  @Test("The second pose sits between its neighbors")
  func secondPoseSilhouette() {
    let configuration = PoofConfiguration(seed: 0x504F_4F46)

    for style in [PoofStyle.classic, .bloom, .snap] {
      let clusters = glyphs(
        for: .clusters,
        in: configuration,
        seed: 0x504F_4F46,
        style: style
      )
      let puffs = glyphs(
        for: .puffs,
        in: configuration,
        seed: 0x504F_4F46,
        style: style
      )
      let cloud = glyphs(
        for: .cloud,
        in: configuration,
        seed: 0x504F_4F46,
        style: style
      )
      let cloudArea = descriptorBoundsArea(cloud)
      let clusterArea = descriptorBoundsArea(clusters)
      let puffArea = descriptorBoundsArea(puffs)

      guard style == .classic else {
        // The expressive styles keep a compact second pose as character.
        #expect(
          clusterArea < puffArea * 0.92,
          "\(style): clusters \(clusterArea), puffs \(puffArea)"
        )
        continue
      }

      // The original contracts from the first frame onward, so classic's
      // second pose belongs between its neighbors rather than under both.
      #expect(
        clusterArea <= cloudArea,
        "classic: clusters \(clusterArea), cloud \(cloudArea)"
      )
      #expect(
        clusterArea >= puffArea,
        "classic: clusters \(clusterArea), puffs \(puffArea)"
      )
    }
  }

  @Test("Every pose exposes bounded work")
  func glyphCounts() {
    let seed: UInt64 = 0x504F_4F46
    let configuration = PoofConfiguration(
      particleCount: 64,
      seed: seed
    )

    #expect(
      PoofSimulation.glyphCount(
        for: .cloud,
        configuration: configuration
      ) == 7
    )
    #expect(
      PoofSimulation.glyphCount(
        for: .clusters,
        configuration: configuration
      ) == 4
    )

    #expect(glyphs(for: .cloud, in: configuration, seed: seed).count == 7)
    #expect(glyphs(for: .clusters, in: configuration, seed: seed).count == 4)
    #expect(glyphs(for: .puffs, in: configuration, seed: seed).count == 64)
    #expect(glyphs(for: .wisps, in: configuration, seed: seed).count == 41)
    #expect(glyphs(for: .ringlets, in: configuration, seed: seed).count == 30)

    for particleCount in [12, 64] {
      let boundedConfiguration = PoofConfiguration(
        particleCount: particleCount
      )

      for pose in PoofPose.allCases {
        #expect(
          PoofSimulation.glyphCount(
            for: pose,
            configuration: boundedConfiguration
          ) <= boundedConfiguration.particleCount
        )
      }
    }
  }

  @Test("Later poses retain progressively fewer puffs")
  func survivalContraction() {
    let seed: UInt64 = 0xCAFE_BABE
    let configuration = PoofConfiguration(
      particleCount: 64,
      seed: seed
    )
    let puffs = glyphs(for: .puffs, in: configuration, seed: seed)
    let wisps = glyphs(for: .wisps, in: configuration, seed: seed)
    let ringlets = glyphs(
      for: .ringlets,
      in: configuration,
      seed: seed
    )

    #expect(puffs.count == configuration.particleCount)
    #expect(puffs.count > wisps.count)
    #expect(wisps.count > ringlets.count)
    #expect(ringlets.isEmpty == false)
    #expect(puffs.count == 64)
    #expect(wisps.count == 41)
    #expect(ringlets.count == 30)
  }

  @Test("Breakup poses use independently authored layouts")
  func independentBreakupLayouts() {
    let seed: UInt64 = 0x504F_4F46
    let configuration = PoofConfiguration(seed: seed)
    let puffs = glyphs(for: .puffs, in: configuration, seed: seed)
    let wisps = glyphs(for: .wisps, in: configuration, seed: seed)
    let ringlets = glyphs(
      for: .ringlets,
      in: configuration,
      seed: seed
    )

    #expect(puffs.count == 28)
    #expect(wisps.count == 18)
    #expect(ringlets.count == 13)
    #expect(
      zip(puffs, wisps).filter { puff, wisp in
        hypot(puff.x - wisp.x, puff.y - wisp.y) > 0.04
      }.count > 12
    )
    #expect(
      zip(wisps, ringlets).filter { wisp, ringlet in
        hypot(wisp.x - ringlet.x, wisp.y - ringlet.y) > 0.04
      }.count > 8
    )
  }

  @Test("Every drawable glyph remains finite and bounded")
  func finiteBoundedGlyphs() {
    let configurations = [
      PoofConfiguration(
        particleCount: 12,
        spread: 0.55,
        seed: 1
      ),
      PoofConfiguration(
        particleCount: 64,
        spread: 1.10,
        seed: .max
      ),
    ]

    for configuration in configurations {
      for seed in [UInt64.min, 0xCAFE_BABE, UInt64.max] {
        for pose in PoofPose.allCases {
          for glyph in glyphs(
            for: pose,
            in: configuration,
            seed: seed
          ) {
            #expect(glyph.x.isFinite)
            #expect(glyph.y.isFinite)
            #expect(glyph.width.isFinite)
            #expect(glyph.height.isFinite)
            #expect(glyph.opacity.isFinite)
            #expect(glyph.rotation.isFinite)
            #expect(abs(glyph.x) <= 0.60)
            #expect(abs(glyph.y) <= 0.60)
            #expect((0...1).contains(glyph.width))
            #expect((0...1).contains(glyph.height))
            #expect((0...1).contains(glyph.opacity))
            #expect(PoofContour.allCases.contains(glyph.contour))
            #expect(PoofPaint.allCases.contains(glyph.paint))
          }
        }
      }
    }
  }

  @Test("Different playback seeds only make slight variations")
  func boundedVariation() {
    let configuration = PoofConfiguration(
      particleCount: 64,
      seed: 0x504F_4F46
    )
    var changedGlyphCount = 0

    for pose in PoofPose.allCases {
      let first = glyphs(
        for: pose,
        in: configuration,
        seed: 1
      )
      let second = glyphs(
        for: pose,
        in: configuration,
        seed: 2
      )

      #expect(first.count == second.count)

      for (firstGlyph, secondGlyph) in zip(first, second) {
        if firstGlyph != secondGlyph {
          changedGlyphCount += 1
        }

        #expect(abs(firstGlyph.x - secondGlyph.x) < 0.08)
        #expect(abs(firstGlyph.y - secondGlyph.y) < 0.08)
        #expect(
          abs(firstGlyph.width - secondGlyph.width)
            <= firstGlyph.width * 0.07
        )
        #expect(
          abs(firstGlyph.height - secondGlyph.height)
            <= firstGlyph.height * 0.07
        )
        #expect(abs(firstGlyph.rotation - secondGlyph.rotation) <= 0.21)
        #expect(firstGlyph.opacity == secondGlyph.opacity)
        #expect(firstGlyph.contour == secondGlyph.contour)
        #expect(firstGlyph.paint == secondGlyph.paint)
        #expect(firstGlyph.tone == secondGlyph.tone)
      }
    }

    #expect(changedGlyphCount > 0)
  }

  @Test("Opening poses stay canonical while breakup poses vary")
  func variationConcentratesInBreakup() {
    let configuration = PoofConfiguration(seed: 0x504F_4F46)
    var openingDistances: [Double] = []
    var breakupDistances: [Double] = []

    for pose in PoofPose.allCases {
      let first = glyphs(
        for: pose,
        in: configuration,
        seed: 0x1111
      )
      let second = glyphs(
        for: pose,
        in: configuration,
        seed: 0x2222
      )

      for (firstGlyph, secondGlyph) in zip(first, second) {
        let distance = hypot(
          firstGlyph.x - secondGlyph.x,
          firstGlyph.y - secondGlyph.y
        )

        if pose == .cloud || pose == .clusters {
          openingDistances.append(distance)
          #expect(distance < 0.012)
          #expect(
            abs(firstGlyph.width - secondGlyph.width)
              < firstGlyph.width * 0.015
          )
          #expect(
            abs(firstGlyph.rotation - secondGlyph.rotation) < 0.025
          )
        } else {
          breakupDistances.append(distance)
        }
      }
    }

    let openingAverage =
      openingDistances.reduce(0, +)
      / Double(openingDistances.count)
    let breakupAverage =
      breakupDistances.reduce(0, +)
      / Double(breakupDistances.count)

    #expect(breakupAverage > openingAverage * 2)
  }

  @Test("Explicit classic style preserves the original descriptors")
  func classicCompatibility() {
    let configuration = PoofConfiguration(seed: 0x504F_4F46)
    let implicit = PoofSimulation.makeFrameSet(
      configuration: configuration,
      variationSeed: 0xCAFE_BABE
    )
    let explicit = PoofSimulation.makeFrameSet(
      configuration: configuration,
      style: .classic,
      variationSeed: 0xCAFE_BABE
    )

    for pose in PoofPose.allCases {
      #expect(implicit.glyphs(for: pose) == explicit.glyphs(for: pose))
    }
  }

  @Test("Every style is deterministic, distinct, and bounded")
  func styledDescriptors() {
    let configuration = PoofConfiguration(
      particleCount: 64,
      spread: 1.10,
      seed: 0x504F_4F46
    )
    let styles: [PoofStyle] = [.classic, .bloom, .snap]

    for style in styles {
      for pose in PoofPose.allCases {
        let first = glyphs(
          for: pose,
          in: configuration,
          seed: 0xCAFE_BABE,
          style: style
        )
        let repeated = glyphs(
          for: pose,
          in: configuration,
          seed: 0xCAFE_BABE,
          style: style
        )

        #expect(first == repeated)
        #expect(first.isEmpty == false)
        #expect(first.count <= 64)

        for glyph in first {
          #expect(glyph.x.isFinite)
          #expect(glyph.y.isFinite)
          #expect(glyph.width.isFinite)
          #expect(glyph.height.isFinite)
          #expect(glyph.opacity.isFinite)
          #expect(glyph.rotation.isFinite)
          #expect(abs(glyph.x) <= 0.60)
          #expect(abs(glyph.y) <= 0.60)
          #expect((0...1).contains(glyph.width))
          #expect((0...1).contains(glyph.height))
          #expect((0...1).contains(glyph.opacity))
        }
      }
    }

    let classic = glyphs(
      for: .puffs,
      in: configuration,
      seed: 0xCAFE_BABE,
      style: .classic
    )

    for style in [PoofStyle.bloom, .snap] {
      #expect(
        glyphs(
          for: .puffs,
          in: configuration,
          seed: 0xCAFE_BABE,
          style: style
        ) != classic
      )
    }
  }

  @Test("Modern styles follow distinct pose trajectories")
  func styleTrajectories() {
    let configuration = PoofConfiguration(seed: 0x504F_4F46)
    let seed: UInt64 = 0xCAFE_BABE
    let classicPuffs = glyphs(
      for: .puffs,
      in: configuration,
      seed: seed
    )
    let bloomPuffs = glyphs(
      for: .puffs,
      in: configuration,
      seed: seed,
      style: .bloom
    )

    #expect(
      meanArea(of: bloomPuffs)
        > meanArea(of: classicPuffs) * 1.8
    )

    let snapRadii = [PoofPose.puffs, .wisps, .ringlets].map { pose in
      meanRadius(
        of: glyphs(
          for: pose,
          in: configuration,
          seed: seed,
          style: .snap
        )
      )
    }

    #expect(snapRadii[0] < snapRadii[1])
    #expect(snapRadii[1] < snapRadii[2])

  }

  @Test("Each style keeps to its own shape vocabulary")
  func styleVocabularies() {
    let expected: [PoofStyle: (Set<PoofContour>, Set<PoofPaint>)] = [
      // Every frame of the original is bumpy multi-lobe puffs. Classic keeps
      // to those and lets size carry the dissipation; rings, curls and flecks
      // belong to the expressive styles.
      .classic: ([.puff4, .puff5], [.fillAndOutline]),
      .bloom: (
        [.puff5, .ring, .curl],
        [.fillAndOutline, .fillOutlineAndInset, .doubleStroke]
      ),
      .snap: (
        [.puff4, .puff5, .fleck, .ring, .curl],
        [.fillAndOutline, .doubleStroke]
      ),
    ]

    for (style, allowed) in expected {
      let configuration = PoofConfiguration(
        particleCount: 64,
        seed: 0x504F_4F46
      )
      var contours: Set<PoofContour> = []
      var paints: Set<PoofPaint> = []

      for pose in PoofPose.allCases {
        for glyph in glyphs(
          for: pose,
          in: configuration,
          seed: 0x504F_4F46,
          style: style
        ) {
          contours.insert(glyph.contour)
          paints.insert(glyph.paint)
        }
      }

      #expect(contours.isSubset(of: allowed.0), "\(style): \(contours)")
      #expect(paints.isSubset(of: allowed.1), "\(style): \(paints)")
    }
  }

  @Test("The styles together use every organic contour")
  func contourCoverage() {
    let seed: UInt64 = 0x504F_4F46
    let configuration = PoofConfiguration(
      particleCount: 64,
      seed: seed
    )
    // Classic is puffs only, so the full vocabulary is reachable across the
    // public styles rather than within any one of them. styleVocabularies
    // pins which shapes belong to which.
    let allGlyphs: [PoofGlyph] = [PoofStyle.classic, .bloom, .snap]
      .flatMap { style in
        PoofPose.allCases.flatMap { pose in
          glyphs(
            for: pose,
            in: configuration,
            seed: seed,
            style: style
          )
        }
      }

    #expect(
      Set(allGlyphs.map { $0.contour })
        == Set(PoofContour.allCases)
    )
    #expect(
      Set(allGlyphs.map { $0.paint })
        == Set(PoofPaint.allCases)
    )
  }

  @Test("Out-of-range fixed glyph indices are absent")
  func fixedGlyphBounds() {
    let configuration = PoofConfiguration.standard

    #expect(
      PoofSimulation.glyph(
        at: 7,
        pose: .cloud,
        configuration: configuration,
        variationSeed: 1
      ) == nil
    )
    #expect(
      PoofSimulation.glyph(
        at: 4,
        pose: .clusters,
        configuration: configuration,
        variationSeed: 1
      ) == nil
    )
    #expect(
      PoofSimulation.glyph(
        at: 28,
        pose: .puffs,
        configuration: configuration,
        variationSeed: 1
      ) == nil
    )
    #expect(
      PoofSimulation.glyph(
        at: 18,
        pose: .wisps,
        configuration: configuration,
        variationSeed: 1
      ) == nil
    )
    #expect(
      PoofSimulation.glyph(
        at: 13,
        pose: .ringlets,
        configuration: configuration,
        variationSeed: 1
      ) == nil
    )
  }

  private func glyphs(
    for pose: PoofPose,
    in configuration: PoofConfiguration,
    seed: UInt64,
    style: PoofStyle = .classic
  ) -> [PoofGlyph] {
    (0..<PoofSimulation.glyphCount(
      for: pose,
      configuration: configuration
    ))
    .compactMap { index in
      PoofSimulation.glyph(
        at: index,
        pose: pose,
        configuration: configuration,
        style: style,
        variationSeed: seed
      )
    }
  }

  private func meanArea(of glyphs: [PoofGlyph]) -> Double {
    glyphs.reduce(0) { area, glyph in
      area + glyph.width * glyph.height
    } / Double(glyphs.count)
  }

  private func meanRadius(of glyphs: [PoofGlyph]) -> Double {
    glyphs.reduce(0) { radius, glyph in
      radius + hypot(glyph.x, glyph.y)
    } / Double(glyphs.count)
  }

  private func descriptorBoundsArea(_ glyphs: [PoofGlyph]) -> Double {
    let bounds = glyphs.reduce(
      (
        minX: Double.infinity,
        minY: Double.infinity,
        maxX: -Double.infinity,
        maxY: -Double.infinity
      )
    ) { bounds, glyph in
      let renderedHeight =
        glyph.height * (glyph.contour == .curl ? 1.60 : 1)
      let cosine = abs(cos(glyph.rotation))
      let sine = abs(sin(glyph.rotation))
      let extentX =
        glyph.width / 2 * cosine
        + renderedHeight / 2 * sine
      let extentY =
        glyph.width / 2 * sine
        + renderedHeight / 2 * cosine

      return (
        min(bounds.minX, glyph.x - extentX),
        min(bounds.minY, glyph.y - extentY),
        max(bounds.maxX, glyph.x + extentX),
        max(bounds.maxY, glyph.y + extentY)
      )
    }

    return (bounds.maxX - bounds.minX) * (bounds.maxY - bounds.minY)
  }

}
