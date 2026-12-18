import TeumCore
import Foundation

// MARK: - Diagnostic Type Definitions

/// Severity levels for diagnostic issues
public enum DiagnosticSeverity: String, CaseIterable, Codable {
    case critical = "Critical" // Prevents import from proceeding
    case error = "Error" // Causes partial import failure
    case warning = "Warning" // May cause issues but import can proceed
    case info = "Info" // Informational only

    public var symbol: String {
        switch self {
        case .critical: "🔴"
        case .error: "🟠"
        case .warning: "🟡"
        case .info: "🔵"
        }
    }
}

/// Categories of import issues
public enum DiagnosticIssueCategory: String, CaseIterable, Codable {
    case audioFile = "Audio Files"
    case metadata = "Metadata"
    case validation = "Validation"
    case dateFormat = "Date Format"
    case idFormat = "ID Format"
    case fileSize = "File Size"
    case dataIntegrity = "Data Integrity"
    case schemaCompatibility = "Schema Compatibility"
    case permissions = "Permissions"
    case storage = "Storage"
    case corruption = "Data Corruption"

    public var icon: String {
        switch self {
        case .audioFile: "🎵"
        case .metadata: "📋"
        case .validation: "✅"
        case .dateFormat: "📅"
        case .idFormat: "🆔"
        case .fileSize: "📦"
        case .dataIntegrity: "🔒"
        case .schemaCompatibility: "📐"
        case .permissions: "🔑"
        case .storage: "💾"
        case .corruption: "⚠️"
        }
    }
}

/// Individual diagnostic issue
public struct DiagnosticIssue: Identifiable, Codable {
    public let id: UUID
    public let category: DiagnosticIssueCategory
    public let severity: DiagnosticSeverity
    public let title: String
    public let description: String
    public let affectedItems: [String]
    public let suggestedFix: String?
    public let automatedFixAvailable: Bool
    public let timestamp: Date

    public init(
        category: DiagnosticIssueCategory,
        severity: DiagnosticSeverity,
        title: String,
        description: String,
        affectedItems: [String] = [],
        suggestedFix: String? = nil,
        automatedFixAvailable: Bool = false
    ) {
        id = UUID()
        self.category = category
        self.severity = severity
        self.title = title
        self.description = description
        self.affectedItems = affectedItems
        self.suggestedFix = suggestedFix
        self.automatedFixAvailable = automatedFixAvailable
        timestamp = Date()
    }
}

/// Summary of diagnostic report
public struct DiagnosticSummary: Codable {
    public let totalNotes: Int
    public let affectedNotes: Int
    public let criticalCount: Int
    public let errorCount: Int
    public let warningCount: Int
    public let infoCount: Int
    public let categoryCounts: [DiagnosticIssueCategory: Int]

    public var overallHealth: String {
        if criticalCount > 0 {
            "🔴 Critical Issues Found"
        } else if errorCount > 0 {
            "🟠 Errors Need Attention"
        } else if warningCount > 0 {
            "🟡 Minor Issues Detected"
        } else {
            "🟢 Import Ready"
        }
    }

    public init(
        totalNotes: Int,
        affectedNotes: Int,
        criticalCount: Int,
        errorCount: Int,
        warningCount: Int,
        infoCount: Int,
        categoryCounts: [DiagnosticIssueCategory: Int]
    ) {
        self.totalNotes = totalNotes
        self.affectedNotes = affectedNotes
        self.criticalCount = criticalCount
        self.errorCount = errorCount
        self.warningCount = warningCount
        self.infoCount = infoCount
        self.categoryCounts = categoryCounts
    }
}

/// Complete diagnostic report
public struct DiagnosticReport: Codable {
    public let reportId: UUID
    public let timestamp: Date
    public let dataSize: Int64
    public let format: ImportFormat?
    public let issues: [DiagnosticIssue]
    public let summary: DiagnosticSummary
    public let recommendations: [String]
    public let canProceed: Bool
    public let estimatedFixTime: TimeInterval?

    public init(
        reportId: UUID,
        timestamp: Date,
        dataSize: Int64,
        format: ImportFormat?,
        issues: [DiagnosticIssue],
        summary: DiagnosticSummary,
        recommendations: [String],
        canProceed: Bool,
        estimatedFixTime: TimeInterval?
    ) {
        self.reportId = reportId
        self.timestamp = timestamp
        self.dataSize = dataSize
        self.format = format
        self.issues = issues
        self.summary = summary
        self.recommendations = recommendations
        self.canProceed = canProceed
        self.estimatedFixTime = estimatedFixTime
    }
}

// MARK: - Codable Conformance

public extension DiagnosticReport {
    internal enum CodingKeys: String, CodingKey {
        case reportId, timestamp, dataSize, format, issues, summary, recommendations, canProceed, estimatedFixTime
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        reportId = try container.decode(UUID.self, forKey: .reportId)
        timestamp = try container.decode(Date.self, forKey: .timestamp)
        dataSize = try container.decode(Int64.self, forKey: .dataSize)
        let formatString = try container.decodeIfPresent(String.self, forKey: .format)
        format = formatString.flatMap { formatValue in ImportFormat(rawValue: formatValue) }
        issues = try container.decode([DiagnosticIssue].self, forKey: .issues)
        summary = try container.decode(DiagnosticSummary.self, forKey: .summary)
        recommendations = try container.decode([String].self, forKey: .recommendations)
        canProceed = try container.decode(Bool.self, forKey: .canProceed)
        estimatedFixTime = try container.decodeIfPresent(TimeInterval.self, forKey: .estimatedFixTime)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(reportId, forKey: .reportId)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encode(dataSize, forKey: .dataSize)
        try container.encodeIfPresent(format?.rawValue, forKey: .format)
        try container.encode(issues, forKey: .issues)
        try container.encode(summary, forKey: .summary)
        try container.encode(recommendations, forKey: .recommendations)
        try container.encode(canProceed, forKey: .canProceed)
        try container.encodeIfPresent(estimatedFixTime, forKey: .estimatedFixTime)
    }
}

/// Pre-validation result
public struct PreValidationResult {
    public let isValid: Bool
    public let issues: [DiagnosticIssue]
    public let canAutoFix: Bool
    public let fixedData: Data?

    public init(
        isValid: Bool,
        issues: [DiagnosticIssue],
        canAutoFix: Bool,
        fixedData: Data?
    ) {
        self.isValid = isValid
        self.issues = issues
        self.canAutoFix = canAutoFix
        self.fixedData = fixedData
    }
}
