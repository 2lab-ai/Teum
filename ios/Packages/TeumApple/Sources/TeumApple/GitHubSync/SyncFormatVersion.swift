import Foundation

/// Canonical per-axis format versions for GitHub sync.
///
/// One constant **per axis**. The matching digits across axes — note payload `2.0`
/// vs. export `2.0`, manifest `3.0` vs. marker `3.0` — are coincidental; never
/// collapse two axes onto one constant. The per-note payload version is owned by
/// `SyncDataFormatter.Version.current`; the export-file schema by
/// `ExportFormatVersion.current` (Application). See
/// `.prd/03-backup-contract.md` §2.
public enum SyncFormatVersion {
    /// Repo manifest (`metadata.json`), backup marker (`.2lab-backup.json`), and the
    /// schema version accepted when detecting an existing backup — one shared axis.
    public static let manifest = "3.0"

    /// Media manifest (`.2lab-manifest.json`).
    public static let mediaManifest = "1.0.0"
}
