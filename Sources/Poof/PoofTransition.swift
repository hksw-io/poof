import SwiftUI

/// How the transitioning view disappears beneath the smoke.
public enum PoofContentRemoval: Hashable, Sendable {
  /// Hides the source as soon as the poof begins.
  case immediate

  /// Keeps the source in place until dense smoke fully covers it.
  case progressive
}

/// A removal-only transition inspired by AppKit's former poof effect.
///
/// The transition keeps insertion quiet. When Reduce Motion is enabled, it
/// replaces the smoke poses with a fade.
public struct PoofTransition: Sendable, Transition {
  private let style: PoofStyle
  private let contentRemoval: PoofContentRemoval
  private let configuration: PoofConfiguration
  private let palette: PoofPalette

  /// Creates a poof transition.
  ///
  /// - Parameters:
  ///   - style: The visual character of the poof.
  ///   - contentRemoval: When the transitioning view disappears.
  ///   - configuration: The poof's density, spread, overscan, and seed.
  ///   - palette: Fill colors for the smoke.
  public init(
    style: PoofStyle = .classic,
    contentRemoval: PoofContentRemoval = .immediate,
    configuration: PoofConfiguration = .standard,
    palette: PoofPalette = .automatic
  ) {
    self.style = style
    self.contentRemoval = contentRemoval
    self.configuration = configuration
    self.palette = palette
  }

  public func body(
    content: Content,
    phase: TransitionPhase
  ) -> some View {
    let state = Self.state(for: phase)

    content.modifier(
      AdaptivePoofModifier(
        progress: state.progress,
        isRemoving: state.isRemoving,
        style: style,
        contentRemoval: contentRemoval,
        configuration: configuration,
        palette: palette
      )
    )
  }

  static func state(for phase: TransitionPhase) -> PoofTransitionState {
    let isRemoving = phase == .didDisappear
    return PoofTransitionState(
      progress: isRemoving ? 1 : 0,
      isRemoving: isRemoving
    )
  }
}

extension Transition where Self == PoofTransition {
  /// A classic removal-only poof with immediate content removal.
  public static func poof(
    _ configuration: PoofConfiguration = .standard,
    palette: PoofPalette = .automatic
  ) -> Self {
    PoofTransition(
      configuration: configuration,
      palette: palette
    )
  }

  /// A styled removal-only poof with immediate content removal.
  public static func poof(
    style: PoofStyle,
    configuration: PoofConfiguration = .standard,
    palette: PoofPalette = .automatic
  ) -> Self {
    PoofTransition(
      style: style,
      configuration: configuration,
      palette: palette
    )
  }

  /// A styled removal-only poof transition with content removal.
  public static func poof(
    style: PoofStyle = .classic,
    contentRemoval: PoofContentRemoval,
    configuration: PoofConfiguration = .standard,
    palette: PoofPalette = .automatic
  ) -> Self {
    PoofTransition(
      style: style,
      contentRemoval: contentRemoval,
      configuration: configuration,
      palette: palette
    )
  }
}

extension Animation {
  /// The timing curve tuned for ``PoofTransition``.
  ///
  /// This is the sequence's own clock: five poses at fifteen frames a second,
  /// one third of a second in total.
  public static var poof: Animation {
    .linear(duration: PoofSimulation.duration)
  }

  /// Returns the fixed poof timing curve.
  ///
  /// Poof playback is always one third of a second. Use ``poof`` instead.
  @available(
    *,
    deprecated,
    message: "Poof playback is fixed at one third of a second; use .poof."
  )
  public static func poof(duration _: Double) -> Animation {
    .poof
  }
}

private struct AdaptivePoofModifier: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @Environment(\.accessibilityReduceTransparency)
  private var reducesTransparency
  @Environment(\.colorSchemeContrast) private var colorSchemeContrast
  // Chosen once per view, so a resize or a rebuild in the middle of a playback
  // cannot turn it into a different poof.
  @State private var playbackSeed = UInt64.random(in: 1...UInt64.max)

  let progress: Double
  let isRemoving: Bool
  let style: PoofStyle
  let contentRemoval: PoofContentRemoval
  let configuration: PoofConfiguration
  let palette: PoofPalette

  func body(content: Content) -> some View {
    content.modifier(
      PoofProgressModifier(
        progress: progress,
        style: style,
        contentRemoval: contentRemoval,
        configuration: configuration,
        seed: configuration.seed ?? playbackSeed,
        palette: PoofResolvedPalette(
          contrast: colorSchemeContrast,
          palette: palette
        ),
        reducesMotion: reducesMotion,
        reducesTransparency: reducesTransparency,
        isRemoving: isRemoving
      )
    )
  }
}

@Animatable
struct PoofProgressModifier: ViewModifier {
  var progress: Double

  @AnimatableIgnored var style: PoofStyle
  @AnimatableIgnored var contentRemoval: PoofContentRemoval
  @AnimatableIgnored var configuration: PoofConfiguration
  @AnimatableIgnored var seed: UInt64
  @AnimatableIgnored var palette: PoofResolvedPalette
  @AnimatableIgnored var reducesMotion: Bool
  @AnimatableIgnored var reducesTransparency: Bool
  @AnimatableIgnored var isRemoving: Bool

  func body(content: Content) -> some View {
    content
      // Only the opacity changes, in every phase. A mask or a branch that
      // appears with the smoke would give the source a new identity, which
      // rebuilds it and drops its state on the poof's first frame.
      .opacity(
        PoofContentVisibility.opacity(
          progress: progress,
          contentRemoval: contentRemoval,
          reducesMotion: reducesMotion
        )
      )
      .allowsHitTesting(!isRemoving)
      .accessibilityHidden(isRemoving)
      .overlay {
        GeometryReader { geometry in
          let canvasSize = PoofLayout.canvasSize(
            for: geometry.size,
            fieldScale: configuration.fieldScale,
            coversSource: PoofLayout.coversSource(
              geometry.size,
              contentRemoval: contentRemoval
            )
          )

          PoofRemovalCanvas(
            progress: PoofSimulation.drawnProgress(for: progress),
            style: style,
            contentRemoval: contentRemoval,
            configuration: configuration,
            seed: seed,
            palette: palette,
            reducesMotion: reducesMotion,
            reducesTransparency: reducesTransparency,
            sourceSize: geometry.size
          )
          .frame(width: canvasSize.width, height: canvasSize.height)
          .position(
            x: geometry.size.width / 2,
            y: geometry.size.height / 2
          )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
  }
}

enum PoofContentVisibility {
  static func opacity(
    progress: Double,
    contentRemoval: PoofContentRemoval,
    reducesMotion: Bool
  ) -> Double {
    let progress =
      if progress.isNaN || progress == -.infinity {
        0.0
      } else if progress == .infinity {
        1.0
      } else {
        min(max(progress, 0), 1)
      }

    if reducesMotion {
      return 1 - progress
    }

    switch contentRemoval {
    case .immediate:
      return progress > 0 ? 0 : 1
    case .progressive:
      // The source stays whole until the dense pose, which covers its bounds.
      // It then goes in one frame, beneath smoke that hides the change.
      if progress <= 0 {
        return 1
      }

      guard let pose = PoofSimulation.pose(for: progress) else {
        return 0
      }

      return pose.rawValue < PoofPose.puffs.rawValue ? 1 : 0
    }
  }
}

enum PoofLayout {
  /// Room for the puffs that reach past the source, and for their shadow.
  private static let smokeMarginRatio = 0.32

  /// Whether the smoke covers the whole view.
  ///
  /// The compact cloud that replaces a view removed at once stops growing at
  /// 160 points, and would leave the rest of a larger view to blink out.
  static func coversSource(
    _ size: CGSize,
    contentRemoval: PoofContentRemoval
  ) -> Bool {
    contentRemoval == .progressive
      || size.width * size.height > 160 * 160
  }

  static func artSide(for size: CGSize) -> CGFloat {
    let width = size.width.isFinite ? max(size.width, 0) : 0
    let height = size.height.isFinite ? max(size.height, 0) : 0
    let geometricMean = (width * height).squareRoot()
    return min(max(geometricMean, 42), 160)
  }

  static func fieldSide(
    for size: CGSize,
    fieldScale: Double
  ) -> CGFloat {
    artSide(for: size) * CGFloat(fieldScale)
  }

  static func canvasSize(
    for size: CGSize,
    fieldScale: Double,
    coversSource: Bool
  ) -> CGSize {
    let fieldSide = fieldSide(for: size, fieldScale: fieldScale)

    guard coversSource else {
      return CGSize(width: fieldSide, height: fieldSide)
    }

    let width = size.width.isFinite ? max(size.width, 0) : 0
    let height = size.height.isFinite ? max(size.height, 0) : 0
    let margin = PoofSmoke.artSide(for: size) * smokeMarginRatio

    return CGSize(
      width: max(fieldSide, width + margin * 2),
      height: max(fieldSide, height + margin * 2)
    )
  }
}

struct PoofTransitionState: Equatable, Sendable {
  let progress: Double
  let isRemoving: Bool
}
