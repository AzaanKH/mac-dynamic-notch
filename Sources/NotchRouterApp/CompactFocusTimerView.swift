import SwiftUI

struct CompactFocusTimerView: View {
  let timer: FocusTimerController
  let hardwareNotchWidth: CGFloat
  let hasPhysicalNotch: Bool
  let isPeek: Bool
  let onSelectSection: (NotchSection) -> Void
  @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

  var body: some View {
    VStack(spacing: 5) {
      if hasPhysicalNotch {
        physicalNotchLayout
      } else {
        softwareNotchLayout
      }

      if isPeek {
        HoverSectionNavigation(
          currentSection: .focus,
          onSelect: onSelectSection
        )
      }
    }
    .padding(.horizontal, 11)
    .padding(.top, isPeek ? 5 : 4)
    .padding(.bottom, isPeek ? 7 : 5)
  }

  private var physicalNotchLayout: some View {
    HStack(spacing: 8) {
      HStack(spacing: 7) {
        timerGlyph(size: 19)
        Text("Focus")
          .font(.callout.weight(.semibold))
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      Color.clear
        .frame(width: max(hardwareNotchWidth - 20, 120))

      HStack(spacing: 7) {
        VStack(alignment: .trailing, spacing: 1) {
          Text(timer.formattedRemaining)
            .font(.notchNumeral(.callout))
            .dashboardTint(.indigo)
            .rollingNumber(timer.formattedRemaining, countsDown: true)
          if isPeek {
            Text(timer.stateLabel)
              .font(.caption)
              .dashboardSecondaryText()
          }
        }
        if isPeek {
          quickControl
        }
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
  }

  private var softwareNotchLayout: some View {
    HStack(spacing: 9) {
      timerGlyph(size: isPeek ? 26 : 21)

      VStack(alignment: .leading, spacing: 2) {
        Text(timer.stateLabel)
          .font(.caption.weight(.semibold))
          .dashboardSecondaryText()
        Text(timer.formattedRemaining)
          .font(.notchNumeral(isPeek ? .title3 : .callout))
          .rollingNumber(timer.formattedRemaining, countsDown: true)
      }

      Spacer(minLength: 8)

      if isPeek {
        quickControl
      } else {
        Image(systemName: timer.phase == .completed ? "checkmark" : "chevron.down")
          .font(.caption.weight(.bold))
          .dashboardTint(timer.phase == .completed ? .green : .white.opacity(0.6))
      }
    }
  }

  private func timerGlyph(size: CGFloat) -> some View {
    ZStack {
      NotchProgressRing(
        progress: timer.progress,
        tint: timer.phase == .completed ? .green : .indigo,
        lineWidth: size >= 21 ? 3 : 2.5,
        isDashed: differentiateWithoutColor && timer.phase != .completed
      )
      Image(systemName: timer.phase == .completed ? "checkmark" : "timer")
        .font(.system(size: size * 0.38, weight: .bold))
        .dashboardTint(timer.phase == .completed ? .green : .indigo)
        .completionBounce(timer.phase == .completed)
    }
    .frame(width: size, height: size)
  }

  @ViewBuilder
  private var quickControl: some View {
    switch timer.phase {
    case .running:
      Button(action: timer.pause) {
        Image(systemName: "pause.fill")
      }
      .buttonStyle(NotchCircularButtonStyle(size: 36, isPrimary: true, typography: .compact))
      .accessibilityLabel("Pause focus timer")
    case .paused:
      Button(action: timer.resume) {
        Image(systemName: "play.fill")
      }
      .buttonStyle(NotchCircularButtonStyle(size: 36, isPrimary: true, typography: .compact))
      .accessibilityLabel("Resume focus timer")
    case .completed:
      Button(action: timer.start) {
        Image(systemName: "arrow.clockwise")
      }
      .buttonStyle(NotchCircularButtonStyle(size: 36, isPrimary: true, typography: .compact))
      .accessibilityLabel("Restart focus timer")
    case .idle:
      EmptyView()
    }
  }
}
