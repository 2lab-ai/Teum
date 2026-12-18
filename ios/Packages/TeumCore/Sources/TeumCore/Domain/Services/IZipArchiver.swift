//
//  IZipArchiver.swift
//  Domain
//
//  L1 Domain Layer - Zip Archive Interface
//  This interface defines the contract for zip archive operations
//  without any knowledge of the actual implementation (L3 concern)

import Foundation

/// Protocol for ZIP archive operations
public protocol IZipArchiver {
    /// Extract a ZIP archive to a directory
    func extractZipArchive(from zipURL: URL, to destDir: URL) throws

    /// Create a ZIP archive from a directory
    func createZipArchive(from sourceDir: URL, to zipURL: URL) throws
}
