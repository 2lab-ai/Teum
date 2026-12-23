//
//  AudioTypes.swift
//  TeumApple
//
//  Shared audio-related types that work on all platforms
//

import TeumCore
import Foundation

// MARK: - Audio Recording Error

public enum AudioRecordingError: LocalizedError {
    case permissionDenied
    case recordingFailed
    case invalidURL
    case playbackFailed
    case conversionFailed

    public var errorDescription: String? {
        switch self {
        case .permissionDenied: NSLocalizedString("Microphone access denied", comment: "")
        case .recordingFailed: LanguageService.shared.localizedString(for: "Recording failed")
        case .invalidURL: LanguageService.shared.localizedString(for: "Invalid audio file URL")
        case .playbackFailed: LanguageService.shared.localizedString(for: "Playback failed")
        case .conversionFailed: LanguageService.shared.localizedString(for: "Audio conversion failed")
        }
    }
}

// MARK: - Audio Recording State

public enum AudioRecordingState {
    case idle
    case recording
    case playing
    case paused
}

// MARK: - Audio Recording Metadata

// AudioRecordingMetadata is now defined in Domain/Protocols/AudioProtocols.swift
// to maintain Clean Architecture principles

/// An AVAudioSession may be starting or flushing a file while the published
/// transport still looks idle. Both playback and capture reserve it before
/// their first await, and only the current owner may close it.
struct AudioSessionLease {
    enum Use { case recording, playback }
    private(set) var owner: Use?
    private(set) var closing = false

    mutating func acquire(_ use: Use) -> Bool {
        guard owner == nil else { return false }
        owner = use
        return true
    }

    mutating func beginClose(_ use: Use) -> Bool {
        guard owner == use, !closing else { return false }
        closing = true
        return true
    }

    mutating func release(_ use: Use) {
        guard owner == use, closing else { return }
        owner = nil
        closing = false
    }
}
