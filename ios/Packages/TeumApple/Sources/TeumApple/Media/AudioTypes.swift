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
        case .recordingFailed: NSLocalizedString("Recording failed", comment: "")
        case .invalidURL: NSLocalizedString("Invalid audio file URL", comment: "")
        case .playbackFailed: NSLocalizedString("Playback failed", comment: "")
        case .conversionFailed: NSLocalizedString("Audio conversion failed", comment: "")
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
