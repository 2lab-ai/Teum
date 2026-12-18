//
//  WidgetPerformanceProfiler.swift
//  Widget
//
//  Performance measurement and optimization tools for widgets
//

import TeumCore
import TeumWidgetSupport
import Foundation
import os.log
import WidgetKit

enum WidgetPerformanceProfiler {
    static let logger = Logger(subsystem: "Widget", category: "Performance")

    // MARK: - Performance Measurement

    /// Measure execution time of a code block
    static func measure<T>(
        operation: String,
        widgetKind: String,
        block: () throws -> T
    ) rethrows -> T {
        let startTime = CFAbsoluteTimeGetCurrent()
        let result = try block()
        let timeElapsed = CFAbsoluteTimeGetCurrent() - startTime
        let timeMs = timeElapsed * 1000.0

        #if DEBUG
            Self.logger.debug("⏱️ [\(widgetKind)] \(operation): \(String(format: "%.2f", timeMs))ms")
        #endif

        // Log performance data
        Self.logger.info("[\(widgetKind)] \(operation): \(timeMs)ms")

        // Alert if over target (150ms for A14)
        if timeMs > 150.0 {
            Self.logger.warning("⚠️ [\(widgetKind)] \(operation) SLOW: \(timeMs)ms > 150ms target")
        }

        return result
    }

    /// Overloaded measure method for simpler usage
    static func measure<T>(
        operation: String,
        block: () throws -> T
    ) rethrows -> T {
        try measure(operation: operation, widgetKind: "Widget", block: block)
    }

    // MARK: - Memory Monitoring

    static func logMemoryUsage(stage: String) {
        logMemoryUsage(operation: stage)
    }

    static func logMemoryUsage(operation: String) {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4

        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }

        if result == KERN_SUCCESS {
            let memoryMB = Double(info.resident_size) / 1024.0 / 1024.0
            #if DEBUG
                Self.logger.debug("💾 Memory after \(operation): \(String(format: "%.1f", memoryMB))MB")
            #endif
            Self.logger.info("Memory after \(operation): \(memoryMB)MB")
        }
    }
}
