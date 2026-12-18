//
//  IMediaService.swift
//  Domain
//
//  L1 Domain Layer - Media Service Interface
//  This interface defines media management operations

import Foundation

/// Media version types
public enum MediaVersion {
    case original
    case optimized
    case thumbnail
}

/// Interface for managing media attachments
public protocol IMediaService {
    /// Get attachments for a specific note
    func getAttachments(for noteId: UUID) -> [MediaAttachment]

    /// Get media URL for an attachment
    func getMediaURL(for attachment: MediaAttachment, version: MediaVersion) -> URL?

    /// Get all media attachments
    var mediaAttachments: [UUID: MediaAttachment] { get }

    /// Process and store media data
    func processAndStore(media: MediaAttachment, data: Data) async throws -> MediaAttachment

    /// Delete media and its associated files
    func deleteMedia(_ media: MediaAttachment) async throws
}
