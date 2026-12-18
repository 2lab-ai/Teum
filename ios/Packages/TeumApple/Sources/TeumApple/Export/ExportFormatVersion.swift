import Foundation

/// Canonical export-file schema version (`EnhancedExportData`).
///
/// A distinct axis from the GitHub note-payload version despite the
/// coincidentally-equal `2.0` digits — do not share a constant across the two.
/// See `.prd/03-backup-contract.md` §2 (format version axes).
public enum ExportFormatVersion {
    public static let current = "2.0"
}
