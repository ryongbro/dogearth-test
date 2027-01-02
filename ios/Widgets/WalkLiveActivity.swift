import ActivityKit
import DogEarthCore
import SwiftUI
import WidgetKit

struct WalkLiveActivity: Widget {
    private static let pine = Color(red: 0.114, green: 0.2, blue: 0.173)
    private static let brass = Color(red: 0.851, green: 0.694, blue: 0.373)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WalkActivityAttributes.self) { context in
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(status(context)).font(.subheadline)
                    clock(context.state).font(.system(size: 40, weight: .light)).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    if context.state.isSharing {
                        Label("위치 공유 중", systemImage: "location.fill").font(.caption).foregroundStyle(Self.brass)
                    }
                    Text(Format.distanceText(context.state.distance)).font(.title2).monospacedDigit()
                }
            }
            .padding(20)
            .foregroundStyle(Color(red: 0.925, green: 0.91, blue: 0.878))
            .activityBackgroundTint(Self.pine)
            .activitySystemActionForegroundColor(Self.brass)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(status(context)).font(.subheadline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.isSharing { Image(systemName: "location.fill").foregroundStyle(Self.brass).accessibilityLabel("위치 공유 중") }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(alignment: .lastTextBaseline) {
                        clock(context.state).font(.system(size: 34, weight: .light)).monospacedDigit()
                        Spacer()
                        Text(Format.distanceText(context.state.distance)).font(.title3).monospacedDigit()
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.pausedElapsed == nil ? "figure.walk" : "pause.fill").foregroundStyle(Self.brass)
            } compactTrailing: {
                clock(context.state).monospacedDigit().frame(maxWidth: 56)
            } minimal: {
                Image(systemName: "figure.walk").foregroundStyle(Self.brass)
            }
        }
    }

    private func status(_ c: ActivityViewContext<WalkActivityAttributes>) -> String {
        c.state.pausedElapsed == nil ? "\(c.attributes.dogName.with(.with)) 산책 중" : "잠시 쉬는 중"
    }

    @ViewBuilder private func clock(_ s: WalkActivityAttributes.ContentState) -> some View {
        if let t = s.pausedElapsed { Text(Format.clock(t)) } else { Text(s.clockStart, style: .timer) }
    }
}
