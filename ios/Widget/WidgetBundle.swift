//
//  WidgetBundle.swift
//  Widget
//

import SwiftUI
import WidgetKit

@main
struct MonoWidgetBundle: WidgetBundle {
    var body: some Widget {
        DDayWidget()
        YearWidget()
        DayWidget()
        WeekWidget()
        WeekProgressWidget()
        WeekSlotsWidget()
        ConfigurableQuickNoteWidget()
        RecordingLiveActivity()
    }
}
