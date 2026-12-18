//
//  DiaryCardContainer.swift
//  App
//
//  Container view that provides dependencies to DiaryCardView
//

import TeumCore
import TeumApple
import SwiftUI

/// Container that provides dependencies to DiaryCardView
/// This wrapper allows DiaryCardView to work both in the main app and widget extension
struct DiaryCardContainer: View {
    let note: DayNote
    let showDateHeader: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onTimeClick: ((Date) -> Void)?

    #if !EXTENSION
        @EnvironmentObject var dayNoteManager: DayNoteManager
    #endif

    var body: some View {
        DiaryCardView(
            note: note,
            showDateHeader: showDateHeader,
            onEdit: onEdit,
            onDelete: onDelete,
            onTimeClick: onTimeClick,
            audioRecordingProvider: audioProvider
        )
    }

    private var audioProvider: ((UUID) -> [AudioRecording])? {
        #if !EXTENSION
            return { noteId in
                dayNoteManager.audioRecordings(for: noteId)
            }
        #else
            return nil
        #endif
    }
}
