import SwiftUI
import WidgetKit

@main
struct MiniBujoWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        HabitsWidget()
    }
}
