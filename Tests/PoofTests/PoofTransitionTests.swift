import SwiftUI
import Testing

@testable import Poof

@MainActor
@Suite("Poof transition")
struct PoofTransitionTests {
  @Test("Poof timing is the fixed five-pose clock")
  func poofAnimationTiming() {
    #expect(Animation.poof == .linear(duration: PoofSimulation.duration))
    #expect(PoofSimulation.duration == 1.0 / 3.0)
  }

  @Test("Playback draws one progress per pose interval")
  func steppedDrawnProgressCollapsesToPoses() {
    let interiorSamples = stride(from: 0.01, through: 0.99, by: 0.01)
    var drawn = Set<Double>()

    for progress in interiorSamples {
      let value = PoofSimulation.drawnProgress(for: progress)

      drawn.insert(value)
      // Collapsing must not move a frame into a neighboring pose.
      #expect(
        PoofSimulation.pose(for: value)
          == PoofSimulation.pose(for: progress)
      )
    }

    #expect(drawn.count == PoofPose.allCases.count)

    // Endpoints pass through so they stay transparent.
    for endpoint in [0.0, 1.0, -1.0, 2.0] {
      #expect(
        PoofSimulation.drawnProgress(for: endpoint) == endpoint
      )
    }
  }

  @Test("Insertion stays quiet")
  func insertion() {
    let state = PoofTransition.state(for: .willAppear)

    #expect(state.progress == 0)
    #expect(!state.isRemoving)
  }

  @Test("Identity keeps the source visible")
  func identity() {
    let state = PoofTransition.state(for: .identity)

    #expect(state.progress == 0)
    #expect(!state.isRemoving)
  }

  @Test("Removal starts the poof and retires source interaction")
  func removal() {
    let state = PoofTransition.state(for: .didDisappear)

    #expect(state.progress == 1)
    #expect(state.isRemoving)
  }

  @Test("Core configuration and transition values are Sendable")
  func sendableTypes() {
    requireSendable(PoofConfiguration.self)
    requireSendable(PoofStyle.self)
    requireSendable(PoofPalette.self)
    requireSendable(PoofContentRemoval.self)
    requireSendable(PoofTransition.self)
  }

  @Test("Styled transition remains available without changing classic API")
  func styledTransitionAPI() {
    let classic = PoofTransition()
    let bloom = PoofTransition(style: .bloom)
    let progressive = PoofTransition(contentRemoval: .progressive)
    let pastelSnap = PoofTransition(
      style: .snap,
      contentRemoval: .progressive,
      palette: .pastel
    )

    requireSendable(type(of: classic))
    requireSendable(type(of: bloom))
    requireSendable(type(of: progressive))
    requireSendable(type(of: pastelSnap))
  }

  @Test("Immediate and progressive removal preserve their source semantics")
  func contentVisibility() {
    #expect(
      PoofContentVisibility.opacity(
        progress: 0,
        contentRemoval: .immediate,
        reducesMotion: false
      ) == 1
    )
    #expect(
      PoofContentVisibility.opacity(
        progress: .leastNonzeroMagnitude,
        contentRemoval: .immediate,
        reducesMotion: false
      ) == 0
    )
    let progressivePoses: [(Double, Double)] = [
      (0.10, 1),
      (0.30, 1),
      // The dense pose covers the bounds, so the source leaves beneath it.
      (0.50, 0),
      (0.70, 0),
      (0.90, 0),
    ]

    for (progress, expectedOpacity) in progressivePoses {
      #expect(
        PoofContentVisibility.opacity(
          progress: progress,
          contentRemoval: .progressive,
          reducesMotion: false
        ) == expectedOpacity
      )
    }
  }

  @Test("Reduce Motion replaces spatial removal with a bounded fade")
  func reduceMotionVisibility() {
    for contentRemoval in [
      PoofContentRemoval.immediate,
      .progressive,
    ] {
      #expect(
        PoofContentVisibility.opacity(
          progress: -.infinity,
          contentRemoval: contentRemoval,
          reducesMotion: true
        ) == 1
      )
      #expect(
        PoofContentVisibility.opacity(
          progress: 0.25,
          contentRemoval: contentRemoval,
          reducesMotion: true
        ) == 0.75
      )
      #expect(
        PoofContentVisibility.opacity(
          progress: .infinity,
          contentRemoval: contentRemoval,
          reducesMotion: true
        ) == 0
      )
    }
  }

  #if canImport(AppKit)
    @Test("Starting a removal keeps the source it removes")
    @MainActor
    func removalKeepsSourceIdentity() {
      // A mask that only exists while the smoke plays gives the source a new
      // identity on the first frame: it is rebuilt and loses its state.
      let counter = MountCounter()
      let host = NSHostingView(
        rootView: MountProbe(counter: counter, progress: 0)
      )
      host.frame = CGRect(x: 0, y: 0, width: 84, height: 84)
      host.layoutSubtreeIfNeeded()
      #expect(counter.mounts == 1)

      for progress in [0.1, 0.5, 0.9] {
        host.rootView = MountProbe(counter: counter, progress: progress)
        host.layoutSubtreeIfNeeded()
      }

      #expect(counter.mounts == 1)
    }
  #endif

  private func requireSendable<T: Sendable>(_: T.Type) {}
}

#if canImport(AppKit)
  @MainActor
  private final class MountCounter {
    var mounts = 0
  }

  private struct MountProbe: View {
    let counter: MountCounter
    let progress: Double

    var body: some View {
      Mounted(counter: counter)
        .modifier(
          PoofProgressModifier(
            progress: progress,
            style: .classic,
            contentRemoval: .progressive,
            configuration: .standard,
            seed: 1,
            palette: PoofResolvedPalette(contrast: .standard),
            reducesMotion: false,
            reducesTransparency: false,
            isRemoving: progress > 0
          )
        )
    }

    private struct Mounted: NSViewRepresentable {
      let counter: MountCounter

      func makeNSView(context: Context) -> NSView {
        counter.mounts += 1
        return NSView()
      }

      func updateNSView(_: NSView, context: Context) {}
    }
  }
#endif
