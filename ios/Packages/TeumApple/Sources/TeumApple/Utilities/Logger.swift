import TeumCore
import Foundation
import os.log

/// Centralized logging system for Mono
public struct MonoLogger: ILogger {
    private let logger: os.Logger

    // MARK: - Subsystem Categories

    public enum Category: String {
        case app = "App"
        case widget = "Widget"
        case audio = "Audio"
        case sync = "Sync"
        case cache = "Cache"
        case analytics = "Analytics"
        case weather = "Weather"
        case recognition = "Recognition"
        case userInterface = "UI"
        case general = "General"
    }

    // MARK: - Shared Instances

    public static let app = MonoLogger(category: .app)
    public static let widget = MonoLogger(category: .widget)
    public static let audio = MonoLogger(category: .audio)
    public static let sync = MonoLogger(category: .sync)
    public static let cache = MonoLogger(category: .cache)
    public static let analytics = MonoLogger(category: .analytics)
    public static let weather = MonoLogger(category: .weather)
    public static let recognition = MonoLogger(category: .recognition)
    public static let userInterface = MonoLogger(category: .userInterface)
    public static let general = MonoLogger(category: .general)

    // MARK: - Initialization

    private init(category: Category) {
        logger = Logger(subsystem: "study.labforadvanced.Mono", category: category.rawValue)
    }

    // MARK: - Logging Methods

    public func debug(_ message: String) {
        logger.debug("\(message)")
    }

    public func info(_ message: String) {
        logger.info("\(message)")
    }

    public func notice(_ message: String) {
        logger.notice("\(message)")
    }

    public func warning(_ message: String) {
        logger.warning("\(message)")
    }

    public func error(_ message: String) {
        logger.error("\(message)")
    }

    public func fault(_ message: String) {
        logger.fault("\(message)")
    }

    // MARK: - Conditional Logging

    func verbose(_ message: String) {
        #if DEBUG
            logger.debug("🔍 \(message)")
        #endif
    }
}

// MARK: - Convenience Extensions

extension MonoLogger {
    /// Log with automatic function/file context
    func trace(_ message: String = "", function: String = #function, file: String = #file, line: Int = #line) {
        let fileName = (file as NSString).lastPathComponent
        logger.debug("📍 \(fileName):\(line) - \(function) \(message)")
    }

    /// Log performance metrics
    func performance(_ operation: String, duration: TimeInterval) {
        logger.info("⏱️ \(operation) took \(String(format: "%.3f", duration))s")
    }

    /// Log network activity
    func network(_ operation: String, url: URL?, statusCode: Int? = nil) {
        var message = "🌐 \(operation)"
        if let url {
            message += " - \(url.absoluteString)"
        }
        if let code = statusCode {
            message += " [\(code)]"
        }
        logger.info("\(message)")
    }
}
