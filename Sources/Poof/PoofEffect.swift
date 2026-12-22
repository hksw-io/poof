import SwiftUI

/// A five-pose smoke effect that can be scrubbed from zero to one.
///
/// Use this view when you need to position the effect yourself. For view
/// removal, ``PoofTransition`` supplies the usual SwiftUI transition API.
public struct PoofEffect: View {
  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @Environment(\.accessibilityReduceTransparency)
  private var reducesTransparency
  @Environment(\.colorSchemeContrast) private var colorSchemeContrast

  private let progress: Double
  private let style: PoofStyle
  private let configuration: PoofConfiguration
  private let palette: PoofPalette

  /// Creates a poof at the supplied progress.
  ///
  /// Values at or below zero render no smoke. Values at or above one render
  /// no smoke after the fifth pose.
  ///
  /// - Parameters:
  ///   - progress: Absolute normalized playback progress.
  ///   - style: The visual character of the poof.
  ///   - configuration: The poof's density, spread, overscan, and seed.
  ///   - palette: Fill colors for the smoke.
  public init(
    progress: Double,
    style: PoofStyle = .classic,
    configuration: PoofConfiguration = .standard,
    palette: PoofPalette = .automatic
  ) {
    self.progress = progress
    self.style = style
    self.configuration = configuration
    self.palette = palette
  }

  public var body: some View {
    PoofPlayback(
      progress: progress,
      style: style,
      configuration: configuration,
      palette: PoofResolvedPalette(
        contrast: colorSchemeContrast,
        palette: palette
      ),
      reducesMotion: reducesMotion,
      reducesTransparency: reducesTransparency,
      artScale: 1
    )
  }
}

extension View {
  /// Plays a poof centered at a point whenever `trigger` changes.
  ///
  /// The point is expressed in this view's local coordinate space. The source
  /// view remains visible and interactive while each poof plays independently.
  ///
  /// - Parameters:
  ///   - location: The center of the poof in local coordinates.
  ///   - size: The artwork's reference side, clamped to `42...160` points.
  ///   - style: The visual character of the poof.
  ///   - configuration: The poof's density, spread, overscan, and seed.
  ///   - palette: Fill colors for the smoke.
  ///   - trigger: A value whose changes start new poofs. The initial value does
  ///     not start one.
  public func poof(
    at location: CGPoint,
    size: CGFloat = 84,
    style: PoofStyle = .classic,
    configuration: PoofConfiguration = .standard,
    palette: PoofPalette = .automatic,
    trigger: some Equatable
  ) -> some View {
    modifier(
      PoofEmitterModifier(
        location: location,
        size: size,
        style: style,
        configuration: configuration,
        palette: palette,
        trigger: trigger
      )
    )
  }
}

struct PoofEmission: Identifiable, Sendable {
  let id: UUID
  let location: CGPoint
  let size: CGFloat
  let style: PoofStyle
  let configuration: PoofConfiguration
  let palette: PoofPalette
  let frameSet: PoofFrameSet

  @MainActor
  init?(
    location: CGPoint,
    size: CGFloat,
    style: PoofStyle,
    configuration: PoofConfiguration,
    palette: PoofPalette,
    id: UUID = UUID()
  ) {
    guard location.x.isFinite, location.y.isFinite else {
      return nil
    }

    let size = size.isFinite ? size : 84

    self.id = id
    self.location = location
    self.size = PoofLayout.artSide(
      for: CGSize(width: size, height: size)
    )
    self.style = style
    self.configuration = configuration
    self.palette = palette
    frameSet = PoofPlayback.makeFrameSet(
      for: configuration,
      style: style
    )
  }
}

private struct PoofEmitterModifier<Trigger: Equatable>: ViewModifier {
  @State private var emissions: [PoofEmission] = []

  let location: CGPoint
  let size: CGFloat
  let style: PoofStyle
  let configuration: PoofConfiguration
  let palette: PoofPalette
  let trigger: Trigger

  func body(content: Content) -> some View {
    content
      .overlay {
        GeometryReader { _ in
          ForEach(emissions) { emission in
            PoofEmissionView(emission: emission) {
              var transaction = Transaction(animation: nil)
              transaction.disablesAnimations = true

              withTransaction(transaction) {
                emissions.removeAll { $0.id == emission.id }
              }
            }
          }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
      .onChange(of: trigger) { _, _ in
        guard
          let emission = PoofEmission(
            location: location,
            size: size,
            style: style,
            configuration: configuration,
            palette: palette
          )
        else {
          return
        }

        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true

        withTransaction(transaction) {
          emissions.append(emission)
        }
      }
  }
}

private struct PoofEmissionView: View {
  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @Environment(\.accessibilityReduceTransparency)
  private var reducesTransparency
  @Environment(\.colorSchemeContrast) private var colorSchemeContrast
  @State private var progress = 0.0

  let emission: PoofEmission
  let completion: @MainActor () -> Void

  var body: some View {
    PoofEmissionArtwork(
      progress: progress,
      emission: emission,
      palette: PoofResolvedPalette(
        contrast: colorSchemeContrast,
        palette: emission.palette
      ),
      reducesMotion: reducesMotion,
      reducesTransparency: reducesTransparency
    )
    .onAppear {
      withAnimation(.poof, completionCriteria: .removed) {
        progress = 1
      } completion: {
        completion()
      }
    }
  }
}

@Animatable
private struct PoofEmissionArtwork: View {
  var progress: Double

  @AnimatableIgnored var emission: PoofEmission
  @AnimatableIgnored var palette: PoofResolvedPalette
  @AnimatableIgnored var reducesMotion: Bool
  @AnimatableIgnored var reducesTransparency: Bool

  var body: some View {
    let canvasSize = PoofLayout.canvasSize(
      for: CGSize(width: emission.size, height: emission.size),
      fieldScale: emission.configuration.fieldScale,
      coversSource: false
    )

    PoofCanvas(
      progress: PoofSimulation.drawnProgress(for: progress),
      palette: palette,
      reducesMotion: reducesMotion,
      reducesTransparency: reducesTransparency,
      artScale: emission.configuration.fieldScale,
      frameSet: emission.frameSet
    )
    .frame(width: canvasSize.width, height: canvasSize.height)
    .position(emission.location)
  }
}

struct PoofPlayback: View {
  @State private var frameSet: PoofFrameSet? = nil

  let progress: Double
  let style: PoofStyle
  let configuration: PoofConfiguration
  let palette: PoofResolvedPalette
  let reducesMotion: Bool
  let reducesTransparency: Bool
  let artScale: Double

  var body: some View {
    PoofCanvas(
      progress: progress,
      palette: palette,
      reducesMotion: reducesMotion,
      reducesTransparency: reducesTransparency,
      artScale: artScale,
      frameSet: frameSet
    )
    .onChange(
      of: PoofPlaybackInput(style: style, configuration: configuration),
      initial: true
    ) { _, input in
      guard
        frameSet?.configuration != input.configuration
          || frameSet?.style != input.style
      else {
        return
      }

      // Cache every pose together so one seed governs the whole playback and
      // the Canvas never generates random values while drawing.
      frameSet = Self.makeFrameSet(
        for: input.configuration,
        style: input.style
      )
    }
  }

  static func makeFrameSet(
    for configuration: PoofConfiguration,
    style: PoofStyle = .classic,
    randomSeed: () -> UInt64 = {
      UInt64.random(in: 1...UInt64.max)
    }
  ) -> PoofFrameSet {
    PoofSimulation.makeFrameSet(
      configuration: configuration,
      style: style,
      variationSeed: configuration.seed
        ?? randomSeed()
    )
  }
}

private struct PoofPlaybackInput: Equatable {
  let style: PoofStyle
  let configuration: PoofConfiguration
}

@Animatable
struct PoofCanvas: View {
  var progress: Double

  @AnimatableIgnored var palette: PoofResolvedPalette
  @AnimatableIgnored var reducesMotion: Bool
  @AnimatableIgnored var reducesTransparency: Bool
  @AnimatableIgnored var artScale: Double
  @AnimatableIgnored var frameSet: PoofFrameSet?

  var body: some View {
    let pose = PoofSimulation.pose(for: progress)

    Canvas(
      opaque: false,
      colorMode: .nonLinear,
      rendersAsynchronously: false
    ) { context, size in
      guard
        !reducesMotion,
        size.width > 0,
        size.height > 0,
        let frameSet,
        let pose
      else {
        return
      }

      let scale =
        artScale.isFinite
        ? max(artScale, 1)
        : 1
      let artSide = min(size.width, size.height) / scale
      let center = CGPoint(x: size.width / 2, y: size.height / 2)
      let detailStyle = PoofArtwork.detailStyle(artSide: artSide)
      let glyphs = frameSet.glyphs(for: pose)

      for (index, glyph) in glyphs.enumerated() {
        PoofArtwork.draw(
          glyph,
          at: index,
          center: center,
          artSide: artSide,
          palette: palette,
          reducesTransparency: reducesTransparency,
          in: context
        )

        if pose == .clusters {
          context.stroke(
            PoofArtwork.curlDetailPath(
              for: glyph,
              center: center,
              artSide: artSide
            ),
            with: .color(palette.detail),
            style: detailStyle
          )
        }
      }

      if pose == .cloud {
        context.stroke(
          PoofArtwork.transformedPath(
            contour: .curl,
            center: CGPoint(
              x: center.x,
              y: center.y - artSide * 0.035
            ),
            width: artSide * 0.52,
            height: artSide * 0.74,
            rotation: 0
          ),
          with: .color(palette.detail),
          style: detailStyle
        )
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

enum PoofArtwork {
  /// The originals put their shadow about 0.043 of the tile below the body,
  /// fading over roughly 0.05 more. That extent does not fit here. The
  /// original artwork runs off its own 128-point tile, while this one stays
  /// inside the canvas it is given, and the measured silhouette already fills
  /// about nine tenths of it; enlarging the shadow either clips the classic
  /// artwork, whose positions are the measured ones and so are not pulled in,
  /// or forces that artwork below the envelope it is fitted to. The extent
  /// therefore stays as it was and the whole fidelity gain is taken in the
  /// shadow's darkness, which costs no room at all.
  static let shadowOffsetRatio = 0.018
  static let shadowBlurRatio = 0.017
  /// How far past its geometry a glyph actually paints, as a fraction of
  /// `artSide`. The drawing limit is derived from this so the two cannot drift
  /// apart the way a pair of hand-tuned constants would.
  ///
  /// A blurred shadow stays faintly visible well past its nominal radius, so
  /// the blur is counted several times over rather than once; the constant is
  /// the outline's half width.
  static let inkOverreach =
    shadowOffsetRatio + shadowBlurRatio * 2.4 + 0.014

  /// The side ink is sized against. Lines and shadows stop growing with the
  /// art where the authored poses do.
  private static func inkSide(_ artSide: Double) -> Double {
    min(artSide, 160)
  }

  static func detailStyle(artSide: Double) -> StrokeStyle {
    StrokeStyle(
      lineWidth: max(0.4, inkSide(artSide) * 0.011),
      lineCap: .round,
      lineJoin: .round
    )
  }

  /// Draws one glyph: its shadow, its fill, and its outline.
  static func draw(
    _ glyph: PoofGlyph,
    at index: Int,
    center: CGPoint,
    artSide: Double,
    palette: PoofResolvedPalette,
    reducesTransparency: Bool,
    in context: GraphicsContext
  ) {
    let ink = inkSide(artSide)
    let outlineWidth = max(0.5, ink * 0.014)
    let path = contourPath(for: glyph, center: center, artSide: artSide)
    let fill = palette.fill(for: glyph.tone, index: index)
    var context = context
    context.opacity =
      reducesTransparency ? max(glyph.opacity, 0.88) : glyph.opacity

    func stroke(_ width: Double) -> StrokeStyle {
      StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    if !reducesTransparency {
      var shadow = context
      shadow.translateBy(x: 0, y: ink * shadowOffsetRatio)
      shadow.addFilter(.blur(radius: max(0.35, ink * shadowBlurRatio)))

      if glyph.paint == .doubleStroke {
        shadow.stroke(
          path,
          with: .color(palette.shadow),
          style: stroke(outlineWidth * 2.15)
        )
      } else {
        shadow.fill(path, with: .color(palette.shadow))
      }
    }

    switch glyph.paint {
    case .fillAndOutline, .fillOutlineAndInset:
      context.fill(path, with: .color(fill))
      context.stroke(
        path,
        with: .color(palette.outline),
        lineWidth: outlineWidth
      )

      if glyph.paint == .fillOutlineAndInset {
        context.stroke(
          contourPath(
            for: glyph,
            center: center,
            artSide: artSide,
            scale: 0.46
          ),
          with: .color(palette.detail),
          style: detailStyle(artSide: artSide)
        )
      }
    case .doubleStroke:
      context.stroke(
        path,
        with: .color(palette.outline),
        style: stroke(outlineWidth * 1.65)
      )
      context.stroke(
        path,
        with: .color(fill),
        style: stroke(outlineWidth * 0.72)
      )
    }
  }

  static func contourPath(
    for glyph: PoofGlyph,
    center: CGPoint,
    artSide: Double,
    scale: Double = 1
  ) -> Path {
    let glyphCenter = CGPoint(
      x: center.x + artSide * glyph.x,
      y: center.y + artSide * glyph.y
    )
    let curlHeightScale = glyph.contour == .curl ? 1.60 : 1

    return transformedPath(
      contour: glyph.contour,
      center: glyphCenter,
      width: artSide * glyph.width * scale,
      height: artSide * glyph.height * scale * curlHeightScale,
      rotation: glyph.rotation
    )
  }

  static func curlDetailPath(
    for glyph: PoofGlyph,
    center: CGPoint,
    artSide: Double
  ) -> Path {
    let glyphCenter = CGPoint(
      x: center.x + artSide * glyph.x,
      y: center.y + artSide * glyph.y
    )

    return transformedPath(
      contour: .curl,
      center: glyphCenter,
      width: artSide * glyph.width * 0.49,
      height: artSide * glyph.height * 0.65,
      rotation: curlDetailRotation(for: glyph)
    )
  }

  private static func curlDetailRotation(for glyph: PoofGlyph) -> Double {
    glyph.x < 0 ? 0.08 : -0.08
  }

  static func transformedPath(
    contour: PoofContour,
    center: CGPoint,
    width: Double,
    height: Double,
    rotation: Double
  ) -> Path {
    // Compose scale, rotation, and translation into one matrix. Chaining
    // `applying` walks and reallocates the element list once per step, and
    // this is the hottest per-glyph call in the renderer.
    Self.unitPath(for: contour)
      .applying(
        CGAffineTransform(scaleX: width, y: height)
          .concatenating(
            CGAffineTransform(rotationAngle: rotation)
          )
          .concatenating(
            CGAffineTransform(
              translationX: center.x,
              y: center.y
            )
          )
      )
  }

  // Canvas transforms these cached unit-space contours for every glyph.
  private static func unitPath(for contour: PoofContour) -> Path {
    switch contour {
    case .puff4:
      puff4Path
    case .puff5:
      puff5Path
    case .ring:
      ringPath
    case .curl:
      curlPath
    case .fleck:
      fleckPath
    }
  }

  private static let puff4Path: Path = {
    var path = Path()
    path.move(to: CGPoint(x: 0, y: -0.31))
    path.addCurve(
      to: CGPoint(x: 0.31, y: 0),
      control1: CGPoint(x: 0.17, y: -0.48),
      control2: CGPoint(x: 0.45, y: -0.32)
    )
    path.addCurve(
      to: CGPoint(x: 0, y: 0.33),
      control1: CGPoint(x: 0.48, y: 0.16),
      control2: CGPoint(x: 0.31, y: 0.47)
    )
    path.addCurve(
      to: CGPoint(x: -0.32, y: 0),
      control1: CGPoint(x: -0.17, y: 0.48),
      control2: CGPoint(x: -0.47, y: 0.31)
    )
    path.addCurve(
      to: CGPoint(x: 0, y: -0.31),
      control1: CGPoint(x: -0.48, y: -0.16),
      control2: CGPoint(x: -0.31, y: -0.46)
    )
    path.closeSubpath()
    return path
  }()

  private static let puff5Path: Path = {
    var path = Path()
    path.move(to: CGPoint(x: 0, y: -0.32))
    path.addCurve(
      to: CGPoint(x: 0.314, y: -0.102),
      control1: CGPoint(x: 0.184, y: -0.454),
      control2: CGPoint(x: 0.375, y: -0.315)
    )
    path.addCurve(
      to: CGPoint(x: 0.188, y: 0.259),
      control1: CGPoint(x: 0.507, y: 0.053),
      control2: CGPoint(x: 0.442, y: 0.255)
    )
    path.addCurve(
      to: CGPoint(x: -0.200, y: 0.275),
      control1: CGPoint(x: 0.100, y: 0.469),
      control2: CGPoint(x: -0.100, y: 0.469)
    )
    path.addCurve(
      to: CGPoint(x: -0.295, y: -0.096),
      control1: CGPoint(x: -0.433, y: 0.250),
      control2: CGPoint(x: -0.497, y: 0.052)
    )
    path.addCurve(
      to: CGPoint(x: 0, y: -0.32),
      control1: CGPoint(x: -0.364, y: -0.328),
      control2: CGPoint(x: -0.199, y: -0.448)
    )
    path.closeSubpath()
    return path
  }()

  private static let ringPath: Path = {
    var path = Path()
    path.move(to: CGPoint(x: 0.48, y: -0.03))
    path.addCurve(
      to: CGPoint(x: 0.02, y: 0.43),
      control1: CGPoint(x: 0.47, y: 0.25),
      control2: CGPoint(x: 0.29, y: 0.45)
    )
    path.addCurve(
      to: CGPoint(x: -0.46, y: 0.02),
      control1: CGPoint(x: -0.25, y: 0.44),
      control2: CGPoint(x: -0.47, y: 0.27)
    )
    path.addCurve(
      to: CGPoint(x: -0.02, y: -0.42),
      control1: CGPoint(x: -0.46, y: -0.24),
      control2: CGPoint(x: -0.27, y: -0.43)
    )
    path.addCurve(
      to: CGPoint(x: 0.48, y: -0.03),
      control1: CGPoint(x: 0.27, y: -0.42),
      control2: CGPoint(x: 0.49, y: -0.28)
    )
    path.closeSubpath()
    return path
  }()

  private static let curlPath: Path = {
    var path = Path()
    path.move(to: CGPoint(x: -0.45, y: 0.12))
    path.addCurve(
      to: CGPoint(x: -0.15, y: 0.08),
      control1: CGPoint(x: -0.37, y: -0.18),
      control2: CGPoint(x: -0.23, y: -0.18)
    )
    path.addCurve(
      to: CGPoint(x: 0.15, y: 0.08),
      control1: CGPoint(x: -0.07, y: -0.19),
      control2: CGPoint(x: 0.07, y: -0.19)
    )
    path.addCurve(
      to: CGPoint(x: 0.45, y: 0.12),
      control1: CGPoint(x: 0.23, y: -0.17),
      control2: CGPoint(x: 0.37, y: -0.16)
    )
    return path
  }()

  private static let fleckPath: Path = {
    var path = Path()
    path.move(to: CGPoint(x: -0.43, y: -0.08))
    path.addCurve(
      to: CGPoint(x: -0.06, y: -0.31),
      control1: CGPoint(x: -0.33, y: -0.26),
      control2: CGPoint(x: -0.19, y: -0.33)
    )
    path.addCurve(
      to: CGPoint(x: 0.44, y: -0.01),
      control1: CGPoint(x: 0.18, y: -0.30),
      control2: CGPoint(x: 0.39, y: -0.19)
    )
    path.addCurve(
      to: CGPoint(x: 0.12, y: 0.29),
      control1: CGPoint(x: 0.47, y: 0.16),
      control2: CGPoint(x: 0.31, y: 0.29)
    )
    path.addCurve(
      to: CGPoint(x: -0.43, y: -0.08),
      control1: CGPoint(x: -0.08, y: 0.30),
      control2: CGPoint(x: -0.39, y: 0.17)
    )
    path.closeSubpath()
    return path
  }()
}

struct PoofResolvedPalette: Sendable {
  let light: Color
  let middle: Color
  let dark: Color
  let outline: Color
  let detail: Color
  let shadow: Color
  private let colors: [Color]

  init(
    contrast: ColorSchemeContrast,
    palette: PoofPalette = .automatic
  ) {
    let hasIncreasedContrast = contrast == .increased

    light = Color(white: 1, opacity: 1)
    middle = Color(white: 0.95, opacity: 1)
    dark = Color(white: 0.86, opacity: 1)
    // Measured from the original frames: outlines composite to 88...104 gray
    // over white, and the drop shadow peaks near 0.37 with a soft falloff.
    // Increased Contrast has to stay clearly darker than that, not merely
    // darker than the old, much lighter defaults.
    outline = Color(
      white: 0,
      opacity: hasIncreasedContrast ? 0.78 : 0.60
    )
    detail = Color(
      white: 0,
      opacity: hasIncreasedContrast ? 0.64 : 0.46
    )
    shadow = Color(
      white: 0,
      opacity: hasIncreasedContrast ? 0.46 : 0.36
    )
    colors = palette.colors
  }

  func fill(
    for tone: PoofTone,
    index: Int
  ) -> Color {
    if colors.isEmpty == false {
      return colors[(index + tone.rawValue) % colors.count]
    }

    return switch tone {
    case .light:
      light
    case .middle:
      middle
    case .dark:
      dark
    }
  }
}
