import CoreData
import TeumCore
import Foundation
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - Format-specific Export Methods

extension NoteExporter {
    // MARK: - Markdown Export

    func exportToMarkdown(notes: [DayNote], includeStatistics: Bool) throws -> Data {
        var markdown = "# Teum\n\n"
        markdown += "**Export Date:** \(DateFormatter.localizedString(from: Date(), dateStyle: .long, timeStyle: .short))\n\n"

        if includeStatistics {
            markdown += generateStatisticsMarkdown(notes: notes)
            markdown += "\n---\n\n"
        }

        markdown += "## Notes\n\n"

        let timestamp = ISO8601DateFormatter()
        timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for note in notes.sorted(by: { $0.date > $1.date }) {
            markdown += "### \(timestamp.string(from: note.date))\n\n"
            markdown += "\(note.text)\n\n---\n\n"
        }
        return Data(markdown.utf8)
    }

    // MARK: - CSV Export

    func exportToCSV(notes: [DayNote]) throws -> Data {
        var csv = "Date,Time,Text,Character Count,Audio Count,Media Count\n"

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"

        let timeFormatter = DateFormatter()
        timeFormatter.locale = dateFormatter.locale
        timeFormatter.dateFormat = "HH:mm:ss"

        let sortedNotes = notes.sorted { $0.date > $1.date }
        for note in sortedNotes {
            let date = dateFormatter.string(from: note.date)
            let time = timeFormatter.string(from: note.date)
            let text = note.text.replacingOccurrences(of: "\"", with: "\"\"")
            let audioCount = note.audioRecordingIds?.count ?? 0
            let mediaCount = note.mediaAttachmentIds?.count ?? 0

            csv += "\"\(date)\",\"\(time)\",\"\(text)\",\(note.charCount),\(audioCount),\(mediaCount)\n"
        }

        let data = Data(csv.utf8)
        return data
    }

    // JSON export routes to `exportEnhanced` (EnhancedExportData, schemaVersion "2.0") — the single
    // canonical export schema. The legacy v1.0 `ExportData` writer was removed; the `ExportData` type
    // survives only as an import read-compat shape (see `NoteImporter`).

    // MARK: - PDF Export

    #if canImport(UIKit)
        func exportToPDF(notes: [DayNote], includeStatistics: Bool) throws -> Data {
            let pdfMetadata: [String: Any] = [
                kCGPDFContextCreator as String: "Mono App",
                kCGPDFContextTitle as String: "Mono Notes Export",
                kCGPDFContextAuthor as String: "Mono User",
            ]

            let format = UIGraphicsPDFRendererFormat()
            format.documentInfo = pdfMetadata

            let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792) // Letter size
            let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)

            let data = renderer.pdfData { context in
                context.beginPage()

                let titleAttributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 24),
                    .foregroundColor: UIColor.label,
                ]

                let bodyAttributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 12),
                    .foregroundColor: UIColor.label,
                ]

                var yPosition: CGFloat = 50

                // Title
                let title = "Mono Notes Export"
                title.draw(at: CGPoint(x: 50, y: yPosition), withAttributes: titleAttributes)
                yPosition += 40

                // Export date
                let dateString = "Export Date: \(DateFormatter.localizedString(from: Date(), dateStyle: .long, timeStyle: .short))"
                dateString.draw(at: CGPoint(x: 50, y: yPosition), withAttributes: bodyAttributes)
                yPosition += 30

                // Statistics (if included)
                if includeStatistics {
                    let statsText = generateStatisticsText(notes: notes)
                    let statsRect = CGRect(x: 50, y: yPosition, width: pageRect.width - 100, height: 200)
                    statsText.draw(in: statsRect, withAttributes: bodyAttributes)
                    yPosition += 220
                }

                // Notes
                let sortedNotes = notes.sorted { $0.date > $1.date }
                for note in sortedNotes.prefix(5) { // Only show first 5 notes for brevity
                    if yPosition > pageRect.height - 100 {
                        context.beginPage()
                        yPosition = 50
                    }

                    let noteDate = DateFormatter.localizedString(from: note.date, dateStyle: .medium, timeStyle: .none)
                    noteDate.draw(at: CGPoint(x: 50, y: yPosition), withAttributes: titleAttributes)
                    yPosition += 25

                    let content = String(note.text.prefix(200))
                    let contentRect = CGRect(x: 50, y: yPosition, width: pageRect.width - 100, height: 60)
                    content.draw(in: contentRect, withAttributes: bodyAttributes)
                    yPosition += 65

                    yPosition += 10
                }
            }

            return data
        }
    #else
        func exportToPDF(notes _: [DayNote], includeStatistics _: Bool) throws -> Data {
            throw ExportError.unsupportedFormat
        }
    #endif
}
