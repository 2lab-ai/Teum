//
//  ILogger.swift
//  Domain
//
//  L1 Domain Layer - Logging Interface
//  This interface defines the contract for logging
//  without any knowledge of the actual logging implementation (L3 concern)

import Foundation

/// Protocol for logging service
public protocol ILogger {
    /// Log an informational message
    func info(_ message: String)

    /// Log a warning message
    func warning(_ message: String)

    /// Log an error message
    func error(_ message: String)

    /// Log a debug message
    func debug(_ message: String)
}

/// Default logger that outputs to console
/// This can be used as a fallback when no infrastructure logger is provided
public struct ConsoleLogger: ILogger {
    public init() {}

    public func info(_ message: String) {
        // Using NSLog as it's the proper way to log in iOS/macOS
        NSLog("[INFO] %@", message)
    }

    public func warning(_ message: String) {
        NSLog("[WARNING] %@", message)
    }

    public func error(_ message: String) {
        NSLog("[ERROR] %@", message)
    }

    public func debug(_ message: String) {
        #if DEBUG
            NSLog("[DEBUG] %@", message)
        #endif
    }
}
