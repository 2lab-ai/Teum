//
//  WidgetExtentions.swift
//  App
//

import TeumCore
typealias DayNote = TeumCore.DayNote
typealias CalendarEvent = TeumCore.CalendarEvent
typealias WeatherData = TeumCore.Weather
typealias DDay = TeumCore.DDay

import SwiftUI

// MARK: - Widget Configuration Types

struct QuickNoteWidgetConfig {
    var showTemplates: Bool = true
    var defaultTemplate: String?
    var accentColor: String = "blue"
}

extension View {
    func widgetBackground(_ backgroundView: some View) -> some View {
        if #available(iOS 17.0, *) {
            return containerBackground(for: .widget) {
                backgroundView
            }
        } else {
            return background(backgroundView)
        }
    }
}
