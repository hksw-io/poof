import SwiftUI

/// The smoke that covers a whole view.
///
/// The authored poses are drawn for something the size of an icon. Stretched
/// over a card, each puff becomes a petal and the breakup a handful of blobs.
/// Here a larger view gets more puffs rather than bigger ones: they stay round
/// and, past 160 points, grow only with the square root of the view.
///
/// The five poses are the authored ones: one cloud, four clouds, dense puffs,
/// wisps, then ringlets. Building a layout takes well under a frame, so nothing
/// is prepared for views that merely carry the transition.
struct PoofSmoke: Sendable {
  struct Puff: Sendable {
    /// Relative to the center of the view.
    var center: CGPoint
    var diameter: Double
    let rotation: Double
    let lobes: Int
    let tone: PoofTone
    /// A stable random order, used wherever some puffs are picked over others.
    let rank: Double
    let key: UInt64
  }

  /// The disc a puff is certain to fill, as a fraction of its diameter.
  static let coveredRadius = 0.385
  /// A puff's nominal diameter as a fraction of the reference side.
  private static let puffRatio = 0.36

  let size: CGSize
  /// The side the authored art would have for smoke of this grain.
  let artSide: Double
  private(set) var puffs: [Puff] = []
  private let seed: UInt64

  private var diameter: Double { artSide * Self.puffRatio }

  init(size: CGSize, seed: UInt64) {
    self.size = size
    self.seed = seed
    artSide = Self.artSide(for: size)

    guard size.width > 0, size.height > 0,
      size.width.isFinite, size.height.isFinite
    else {
      return
    }

    layOutPuffs()
    coverBounds()
  }

  static func artSide(for size: CGSize) -> Double {
    let width = size.width.isFinite ? max(size.width, 24) : 24
    let height = size.height.isFinite ? max(size.height, 24) : 24
    let side = max((width * height).squareRoot(), 42)
    let grain = side <= 160 ? side : (side * 160).squareRoot()

    // A thin row takes puffs that fit its height. The last bound keeps the
    // number of puffs in check for very large or very long views.
    return max(min(grain, min(width, height) * 2), side * 0.35)
  }

  // MARK: - Layout

  /// Places the dense pose on a jittered hexagonal grid.
  private mutating func layOutPuffs() {
    let columnSpacing = diameter * 0.56
    let rowSpacing = columnSpacing * 0.866
    let inset = diameter * 0.16
    let width = max(size.width - inset * 2, 1)
    let height = max(size.height - inset * 2, 1)
    let intervals = max(Int((width / columnSpacing).rounded(.up)), 1)
    let rowCount = max(Int((height / rowSpacing).rounded(.up)), 1) + 1

    for row in 0..<rowCount {
      let isOffset = !row.isMultiple(of: 2)

      for column in 0...(isOffset ? intervals + 1 : intervals) {
        let key = UInt64(puffs.count + 1) &* 0x40
        let position =
          isOffset
          ? min(max((Double(column) - 0.5) / Double(intervals), 0), 1)
          : Double(column) / Double(intervals)
        var x =
          (position - 0.5) * width
          + noise(key + 1, -0.13...0.13) * diameter
        var y =
          (Double(row) / Double(rowCount - 1) - 0.5) * height
          + noise(key + 2, -0.13...0.13) * diameter
        let puffDiameter =
          diameter
          * (noise(key + 4, 0...1) > 0.72
            ? noise(key + 5, 1.15...1.5)
            : noise(key + 5, 0.82...1.12))

        // Let the rim breathe and its middles bulge, so the smoke has the
        // outline of a cloud rather than that of the view.
        if max(abs(x) / width, abs(y) / height) > 0.4 {
          let push = noise(key + 3, -0.04...0.14) * diameter
          let distance = max(hypot(x, y), 1)
          x += x / distance * push
          y += y / distance * push
        }

        let edgeX = min(max(x / (width / 2), -1), 1)
        let edgeY = min(max(y / (height / 2), -1), 1)
        x += edgeX * (1 - edgeY * edgeY) * diameter * 0.16
        y += edgeY * (1 - edgeX * edgeX) * diameter * 0.16

        let reach =
          noise(key + 10, 0.12...0.52) * diameter - puffDiameter * 0.46
        let limitX = max(size.width / 2 + reach, 0)
        let limitY = max(size.height / 2 + reach, 0)

        puffs.append(
          Puff(
            center: CGPoint(
              x: min(max(x, -limitX), limitX),
              y: min(max(y, -limitY), limitY)
            ),
            diameter: puffDiameter,
            rotation: noise(key + 7, 0...(2 * .pi)),
            lobes: 5 + Int(noise(key + 8, 0...2.99)),
            tone: noise(key + 6, 0...1) > 0.80 ? .middle : .light,
            rank: noise(key + 9, 0...1),
            key: key
          )
        )
      }
    }
  }

  /// Grows puffs until their certain discs leave no part of the view bare.
  ///
  /// The dense pose is where the view goes, so it may not leave a gap. The
  /// clouds are drawn from the same puffs and inherit the closed interior.
  private mutating func coverBounds() {
    let columns = max(Int((size.width / (diameter * 0.15)).rounded(.up)), 1)
    let rows = max(Int((size.height / (diameter * 0.15)).rounded(.up)), 1)
    let cellWidth = size.width / Double(columns)
    let cellHeight = size.height / Double(rows)
    let slack = hypot(cellWidth, cellHeight) / 2

    for row in 0..<rows {
      let y = (Double(row) + 0.5) * cellHeight - size.height / 2

      for column in 0..<columns {
        let x = (Double(column) + 0.5) * cellWidth - size.width / 2
        var nearest = 0
        var gap = Double.infinity

        for index in puffs.indices {
          let puff = puffs[index]
          let deltaX = puff.center.x - x
          let deltaY = puff.center.y - y
          let candidate =
            (deltaX * deltaX + deltaY * deltaY).squareRoot()
            - puff.diameter * Self.coveredRadius

          if candidate < gap {
            gap = candidate
            nearest = index
          }
        }

        if gap + slack > 0 {
          puffs[nearest].diameter += (gap + slack) / Self.coveredRadius
        }
      }
    }
  }

  // MARK: - Poses

  /// Puffs that share one outline, back to front within a pose.
  typealias Cloud = [Puff]

  /// The opening cloud, built from overlapping masses like the original's.
  ///
  /// - Parameter reach: How much of the view the cloud spans.
  func openingClouds(reach: Double) -> [Cloud] {
    let halfWidth = size.width / 2
    let halfHeight = size.height / 2
    let core = puffs.filter {
      hypot($0.center.x / halfWidth, $0.center.y / halfHeight) < 0.6 + reach * 0.5
    }.map {
      scaled(
        $0,
        about: .zero,
        position: reach,
        diameter: 0.55 + reach * 0.45
      )
    }
    let rim = (0..<6).map { index in
      let angle = -Double.pi / 2 + Double(index) / 6 * 2 * .pi
      return CGPoint(
        x: cos(angle) * halfWidth * reach * 0.62,
        y: sin(angle) * halfHeight * reach * 0.62
      )
    }.sorted { $0.y < $1.y }

    return (rim + [CGPoint(x: 0, y: halfHeight * reach * 0.10)]).map { mass in
      core.filter {
        hypot(
          ($0.center.x - mass.x) / halfWidth,
          ($0.center.y - mass.y) / halfHeight
        ) < reach * 0.44
      }
    }
  }

  /// Four clouds: one in each corner, or in a line when the view is long.
  func clusterClouds() -> [Cloud] {
    let halfWidth = size.width / 2
    let halfHeight = size.height / 2
    let centers: [CGPoint] =
      if size.width > size.height * 2.2 {
        [-0.75, -0.25, 0.25, 0.75].map { CGPoint(x: $0 * halfWidth, y: 0) }
      } else if size.height > size.width * 2.2 {
        [-0.75, -0.25, 0.25, 0.75].map { CGPoint(x: 0, y: $0 * halfHeight) }
      } else {
        [(-0.5, -0.5), (0.5, -0.5), (-0.5, 0.5), (0.5, 0.5)].map {
          CGPoint(x: $0.0 * halfWidth, y: $0.1 * halfHeight)
        }
      }
    var clouds = [Cloud](repeating: [], count: centers.count)

    for puff in puffs {
      let nearest = centers.indices.min {
        distance(puff.center, centers[$0]) < distance(puff.center, centers[$1])
      }
      clouds[nearest ?? 0].append(puff)
    }

    return zip(clouds, centers).map { cloud, center in
      let reachX = cloud.map { abs($0.center.x - center.x) }.max() ?? 0
      let reachY = cloud.map { abs($0.center.y - center.y) }.max() ?? 0

      // Dropping the corners is what makes each one a cloud and not a tile.
      return cloud.filter {
        hypot(
          ($0.center.x - center.x) / max(reachX, 1),
          ($0.center.y - center.y) / max(reachY, 1)
        ) < 1.16
      }.map { scaled($0, about: center, position: 0.86, diameter: 0.92) }
    }
  }

  /// The authored breakup glyphs, repeated until they fill the view.
  ///
  /// Each glyph takes the place of a dense puff, so what is left of the smoke
  /// stays where the smoke was. Positions are in units of ``artSide``.
  func breakupGlyphs(
    _ authored: [PoofGlyph],
    pose: PoofPose,
    style: PoofStyle,
    spread: Double
  ) -> [PoofGlyph] {
    guard !authored.isEmpty, !puffs.isEmpty else {
      return []
    }

    let area = size.width * size.height / (artSide * artSide)
    let count = max(Int((Double(authored.count) * area).rounded()), 5)
    let reach =
      (pose == .wisps ? 0.98 : 0.90)
      * spread / PoofConfiguration.standard.spread
    let limitX = size.width / 2 + diameter * 0.25
    let limitY = size.height / 2 + diameter * 0.25

    return survivors(count).enumerated().map { index, puff in
      let glyph = authored[index % authored.count]
      let scale = noise(puff.key + 43, 0.85...1.2)
      let rotation =
        switch style {
        case .classic: glyph.rotation + puff.rotation
        case .bloom: glyph.rotation
        // Snap throws its pieces outward from the middle.
        case .snap: atan2(puff.center.y, puff.center.x)
        }

      return PoofGlyph(
        x: min(max(puff.center.x * reach, -limitX), limitX) / artSide,
        y: min(max(puff.center.y * reach, -limitY), limitY) / artSide,
        width: glyph.width * scale,
        height: glyph.height * scale,
        opacity: glyph.opacity,
        contour: glyph.contour,
        paint: glyph.paint,
        rotation: rotation,
        tone: glyph.tone
      )
    }
  }

  /// Picks evenly spread puffs, each one the farthest from those before it.
  ///
  /// A shorter list is always the start of a longer one, so the ringlets are
  /// what remains of the wisps.
  private func survivors(_ count: Int) -> [Puff] {
    var remaining = puffs.sorted { $0.rank < $1.rank }
    var clearance = [Double](repeating: .infinity, count: remaining.count)
    var picked: [Puff] = []

    while picked.count < count, !remaining.isEmpty {
      var best = 0
      var bestScore = -Double.infinity

      for index in remaining.indices {
        let score = clearance[index] * (0.6 + 0.4 * remaining[index].rank)

        if score > bestScore {
          best = index
          bestScore = score
        }
      }

      let puff = remaining.remove(at: best)
      clearance.remove(at: best)
      picked.append(puff)

      for index in remaining.indices {
        clearance[index] = min(
          clearance[index],
          distance(remaining[index].center, puff.center)
        )
      }
    }

    return picked
  }

  private func scaled(
    _ puff: Puff,
    about center: CGPoint,
    position: Double,
    diameter: Double
  ) -> Puff {
    var puff = puff
    puff.center = CGPoint(
      x: center.x + (puff.center.x - center.x) * position,
      y: center.y + (puff.center.y - center.y) * position
    )
    puff.diameter *= diameter
    return puff
  }

  private func distance(_ first: CGPoint, _ second: CGPoint) -> Double {
    hypot(first.x - second.x, first.y - second.y)
  }

  private func noise(
    _ key: UInt64,
    _ range: ClosedRange<Double>
  ) -> Double {
    PoofNoise.value(seed: seed, key: key, in: range)
  }
}

// MARK: - Drawing

extension PoofSmoke {
  /// Draws one pose around the origin of `context`.
  func draw(
    _ pose: PoofPose,
    frameSet: PoofFrameSet,
    openingReach: Double,
    palette: PoofResolvedPalette,
    reducesTransparency: Bool,
    in context: GraphicsContext
  ) {
    switch pose {
    case .cloud, .clusters:
      // The first cloud stays behind the four, so nothing it covered returns.
      var clouds = openingClouds(reach: openingReach)

      if pose == .clusters {
        clouds += clusterClouds()
      }

      for (index, cloud) in clouds.enumerated() where !cloud.isEmpty {
        draw(
          cloud,
          fill: palette.fill(for: .light, index: index),
          palette: palette,
          castsShadow: !reducesTransparency,
          in: context
        )
      }
    case .puffs:
      drawPuffs(
        palette: palette,
        castsShadow: !reducesTransparency,
        in: context
      )
    case .wisps, .ringlets:
      let glyphs = breakupGlyphs(
        frameSet.glyphs(for: pose),
        pose: pose,
        style: frameSet.style,
        spread: frameSet.configuration.spread
      )

      for (index, glyph) in glyphs.enumerated() {
        PoofArtwork.draw(
          glyph,
          at: index,
          center: .zero,
          artSide: artSide,
          palette: palette,
          reducesTransparency: reducesTransparency,
          in: context
        )
      }
    }
  }

  private var outlineWidth: Double {
    min(max(diameter * 0.036, 0.6), 2.2)
  }

  private func draw(
    _ cloud: Cloud,
    fill: Color,
    palette: PoofResolvedPalette,
    castsShadow: Bool,
    in context: GraphicsContext
  ) {
    var outline = Path()

    for puff in cloud {
      outline.addPath(path(for: puff))
    }

    if castsShadow {
      drawShadow(of: outline, color: palette.shadow, in: context)
    }

    // Stroking every puff and then filling every puff leaves only the outline
    // of the whole cloud. White goes under both so that what the smoke covers
    // cannot tint a translucent outline or fill.
    context.stroke(outline, with: .color(.white), lineWidth: outlineWidth * 2)
    context.stroke(
      outline,
      with: .color(palette.outline),
      lineWidth: outlineWidth * 2
    )
    context.fill(outline, with: .color(.white))
    context.fill(outline, with: .color(fill))

    for mark in marks(in: cloud) {
      context.stroke(
        mark,
        with: .color(palette.detail),
        style: StrokeStyle(
          lineWidth: outlineWidth * 0.8,
          lineCap: .round,
          lineJoin: .round
        )
      )
    }
  }

  private func drawPuffs(
    palette: PoofResolvedPalette,
    castsShadow: Bool,
    in context: GraphicsContext
  ) {
    let ordered = puffs.sorted { $0.diameter > $1.diameter }

    for (index, puff) in ordered.enumerated() {
      let path = path(for: puff)

      // Each puff shades the ones behind it, which is what tells them apart.
      if castsShadow {
        drawShadow(of: path, color: palette.shadow, in: context)
      }

      context.fill(
        path,
        with: .color(palette.fill(for: puff.tone, index: index))
      )
      context.stroke(
        path,
        with: .color(palette.outline),
        lineWidth: outlineWidth
      )
    }
  }

  private func drawShadow(
    of path: Path,
    color: Color,
    in context: GraphicsContext
  ) {
    var shadow = context
    shadow.translateBy(x: 0, y: diameter * 0.05)
    shadow.addFilter(.blur(radius: diameter * 0.05))
    shadow.fill(path, with: .color(color))
  }

  /// Curls spaced apart and well inside the cloud's outline.
  private func marks(in cloud: Cloud) -> [Path] {
    var centers: [CGPoint] = []

    return cloud.sorted { $0.rank < $1.rank }.compactMap { puff in
      let center = puff.center
      let isApart = centers.allSatisfy {
        hypot($0.x - center.x, ($0.y - center.y) * 1.3) > diameter
      }

      guard
        isApart,
        (0..<8).allSatisfy({ step in
          let angle = Double(step) * .pi / 4
          let point = CGPoint(
            x: center.x + cos(angle) * diameter * 0.62,
            y: center.y + sin(angle) * diameter * 0.5
          )
          return cloud.contains {
            distance($0.center, point) < $0.diameter * Self.coveredRadius
          }
        })
      else {
        return nil
      }

      centers.append(center)
      let width = diameter * noise(puff.key + 41, 0.62...0.95)

      return PoofArtwork.transformedPath(
        contour: .curl,
        center: center,
        width: width,
        height: width * 0.72,
        rotation: noise(puff.key + 42, -0.14...0.14)
      )
    }
  }

  /// A round puff with uneven lobes.
  func path(for puff: Puff) -> Path {
    let lobes = Double(puff.lobes)
    let angles = (0..<puff.lobes).map { index in
      (Double(index) + noise(puff.key + 20 + UInt64(index), -0.16...0.16))
        / lobes * 2 * .pi + puff.rotation
    }
    let cusp = puff.diameter * Self.coveredRadius
    let crest = puff.diameter * (Self.coveredRadius + 0.62 / lobes) * 1.13

    func point(_ angle: Double, _ radius: Double) -> CGPoint {
      CGPoint(
        x: puff.center.x + cos(angle) * radius,
        y: puff.center.y + sin(angle) * radius
      )
    }

    var path = Path()
    path.move(to: point(angles[0], cusp))

    for (index, start) in angles.enumerated() {
      let end =
        index + 1 < angles.count ? angles[index + 1] : angles[0] + 2 * .pi
      let span = end - start
      path.addCurve(
        to: point(end, cusp),
        control1: point(start + span * 0.10, crest),
        control2: point(end - span * 0.10, crest)
      )
    }

    path.closeSubpath()
    return path
  }
}

/// The smoke a removal plays over its source.
struct PoofRemovalCanvas: View {
  let progress: Double
  let style: PoofStyle
  let contentRemoval: PoofContentRemoval
  let configuration: PoofConfiguration
  let seed: UInt64
  let palette: PoofResolvedPalette
  let reducesMotion: Bool
  let reducesTransparency: Bool
  let sourceSize: CGSize

  var body: some View {
    // Everything is resolved here, once per held pose. At rest there is none.
    let pose = reducesMotion ? nil : PoofSimulation.pose(for: progress)
    let frameSet = pose.map { _ in
      PoofSimulation.makeFrameSet(
        configuration: configuration,
        style: style,
        variationSeed: seed
      )
    }

    if PoofLayout.coversSource(sourceSize, contentRemoval: contentRemoval) {
      let smoke = pose.map { _ in PoofSmoke(size: sourceSize, seed: seed) }

      Canvas(
        opaque: false,
        colorMode: .nonLinear,
        rendersAsynchronously: false
      ) { context, size in
        guard let pose, let frameSet, let smoke else {
          return
        }

        context.translateBy(x: size.width / 2, y: size.height / 2)
        smoke.draw(
          pose,
          frameSet: frameSet,
          // A view that leaves at once has nothing left to eat into, so its
          // first cloud already fills the space.
          openingReach: contentRemoval == .progressive ? 0.55 : 0.86,
          palette: palette,
          reducesTransparency: reducesTransparency,
          in: context
        )
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    } else {
      PoofCanvas(
        progress: progress,
        palette: palette,
        reducesMotion: reducesMotion,
        reducesTransparency: reducesTransparency,
        artScale: configuration.fieldScale,
        frameSet: frameSet
      )
    }
  }
}
