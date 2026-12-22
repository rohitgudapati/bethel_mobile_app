import ActivityKit
import SwiftUI
import WidgetKit

/// The Lock Screen card and Dynamic Island while the church is live (wireframe AH4).
/// Started and ended by the church's server; tapping it opens the app on the live stream.
@main
struct BethelLiveBundle: WidgetBundle {
  var body: some Widget {
    BethelLiveActivityWidget()
  }
}

private let forest = Color(red: 0x20 / 255, green: 0x3B / 255, blue: 0x36 / 255)
private let brass = Color(red: 0xE2 / 255, green: 0xCF / 255, blue: 0xAE / 255)
private let liveRed = Color(red: 0xD9 / 255, green: 0x78 / 255, blue: 0x5F / 255)
private let watchURL = URL(string: "bethelprayerhouse://live")!

private struct Mark: View {
  var size: CGFloat
  var body: some View {
    Text("B")
      .font(.system(size: size * 0.55, weight: .semibold, design: .serif))
      .foregroundColor(brass)
      .frame(width: size, height: size)
      .background(RoundedRectangle(cornerRadius: size * 0.26).fill(forest))
  }
}

private struct LiveBadge: View {
  var body: some View {
    HStack(spacing: 5) {
      Circle().fill(liveRed).frame(width: 8, height: 8)
      Text("LIVE").font(.system(size: 13, weight: .bold)).foregroundColor(liveRed)
    }
  }
}

@available(iOS 16.1, *)
struct BethelLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: BethelLiveAttributes.self) { context in
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 10) {
          Mark(size: 34)
          VStack(alignment: .leading, spacing: 1) {
            Text(context.attributes.church).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
            Text(context.state.title).font(.system(size: 13)).foregroundColor(.white.opacity(0.7))
          }
          Spacer()
          LiveBadge()
        }
        HStack {
          Text(context.state.detail.isEmpty ? "Tap to watch the service" : context.state.detail)
            .font(.system(size: 14))
            .foregroundColor(.white.opacity(0.85))
            .lineLimit(2)
          Spacer()
          Link(destination: watchURL) {
            Label("Watch", systemImage: "play.circle")
              .font(.system(size: 15, weight: .semibold))
              .foregroundColor(.black)
              .padding(.horizontal, 16)
              .padding(.vertical, 9)
              .background(Capsule().fill(Color.white))
          }
        }
      }
      .padding(16)
      .activityBackgroundTint(forest)
      .activitySystemActionForegroundColor(.white)
      .widgetURL(watchURL)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) { Mark(size: 30) }
        DynamicIslandExpandedRegion(.trailing) { LiveBadge() }
        DynamicIslandExpandedRegion(.bottom) {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text(context.state.title).font(.system(size: 15, weight: .semibold))
              if !context.state.detail.isEmpty {
                Text(context.state.detail).font(.system(size: 13)).foregroundColor(.white.opacity(0.7)).lineLimit(1)
              }
            }
            Spacer()
            Link(destination: watchURL) {
              Label("Watch", systemImage: "play.circle").font(.system(size: 14, weight: .semibold))
            }
          }
        }
      } compactLeading: {
        Mark(size: 22)
      } compactTrailing: {
        LiveBadge()
      } minimal: {
        Circle().fill(liveRed).frame(width: 9, height: 9)
      }
      .widgetURL(watchURL)
      .keylineTint(liveRed)
    }
  }
}
