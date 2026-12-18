import TeumCore
import Foundation

extension NoteImporter {
    func parseCSVImport(_ data: Data) throws -> ImportData {
        let csv = try textFile(data, type: .csvData)
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyy-MM-dd HH:mm:ss"
        clock.isLenient = false
        var notes: [ImportableNote] = []
        var header = true
        try readCSVRows(csv) { row in
            if header {
                header = false
                guard row.prefix(3) == ["Date", "Time", "Text"] else {
                    throw self.invalidText(.csvData, "Expected Date,Time,Text columns.")
                }
                return
            }
            guard row.count >= 3 else { throw self.invalidText(.csvData, "Incomplete CSV row.") }
            // CSV stores wall time on the exporting device. Parse locally, then normalize to UTC.
            let stamp = row[0] + " " + row[1]
            guard let date = clock.date(from: stamp), clock.string(from: date) == stamp else {
                throw self.invalidText(.csvData, "Expected a valid local date and time (yyyy-MM-dd,HH:mm:ss).")
            }
            notes.append(self.textNote(date: self.isoDateFormatter.string(from: date), text: row[2]))
        }
        guard !notes.isEmpty else { throw invalidText(.csvData, "CSV contains no notes.") }
        return textImport(notes, source: "CSV")
    }

    private func readCSVRows(_ csv: String, emit: ([String]) throws -> Void) throws {
        enum Field { case plain, quoted, afterQuote }
        var state = Field.plain
        var row: [String] = []
        var field = ""
        func finishRow() throws {
            if !row.isEmpty || !field.isEmpty {
                row.append(field)
                try emit(row)
            }
            row.removeAll(keepingCapacity: true)
            field = ""
            state = .plain
        }
        for char in csv {
            if state == .quoted {
                if char == "\"" { state = .afterQuote } else { field.append(char) }
            } else if char == "," {
                row.append(field)
                field = ""
                state = .plain
            } else if char == "\n" || char == "\r" || char == "\r\n" {
                try finishRow()
            } else if char == "\"" && state == .afterQuote {
                field.append(char)
                state = .quoted
            } else if char == "\"" && field.isEmpty {
                state = .quoted
            } else if char == "\"" || state == .afterQuote {
                throw invalidText(.csvData, "Unexpected text next to a quoted field.")
            } else {
                field.append(char)
            }
        }
        guard state != .quoted else { throw invalidText(.csvData, "Unclosed quoted field.") }
        try finishRow()
    }

    func parseMarkdownImport(_ data: Data) throws -> ImportData {
        let document = try textFile(data, type: .markdownData).replacingOccurrences(of: "\r\n", with: "\n")
        let start = "## Notes\n\n### "
        let end = "\n\n---\n\n"
        guard let range = document.range(of: start), document.hasSuffix(end),
              range.upperBound <= document.index(document.endIndex, offsetBy: -end.count)
        else { throw invalidText(.markdownData, "Expected a Teum Notes section with a final separator.") }

        // Split only at an export boundary. Headings and blank lines inside the note are content.
        let body = document[range.upperBound...].dropLast(end.count)
        let notes = try body.components(separatedBy: end + "### ").map { section in
            guard let divider = section.range(of: "\n\n") else {
                throw invalidText(.markdownData, "Missing note timestamp.")
            }
            let stamp = String(section[..<divider.lowerBound])
            guard let date = isoDateFormatterWithFractionalSeconds.date(from: stamp),
                  isoDateFormatterWithFractionalSeconds.string(from: date) == stamp
            else { throw invalidText(.markdownData, "Expected a valid UTC timestamp with milliseconds.") }
            return textNote(date: stamp, text: String(section[divider.upperBound...]))
        }
        return textImport(notes, source: "Markdown")
    }

    private func textFile(_ data: Data, type: ImportErrorContext.ImportItemType) throws -> String {
        guard var text = String(data: data, encoding: .utf8) else {
            throw invalidText(type, "Could not decode file as UTF-8.")
        }
        if text.first == "\u{FEFF}" { text.removeFirst() }
        return text
    }

    private func invalidText(_ type: ImportErrorContext.ImportItemType, _ reason: String) -> TeumCore.ImportError {
        .fileNotReadable(context: ImportErrorContext(
            itemType: type,
            itemIdentifier: type == .csvData ? "csv_file" : "markdown_file",
            itemDescription: nil,
            failureReason: reason,
            suggestedAction: "Choose a UTF-8 file exported by Teum."
        ))
    }

    private func textNote(date: String, text: String) -> ImportableNote {
        ImportableNote(id: UUID().uuidString, date: date, text: text, charCount: text.count, audioRecordingIds: nil)
    }

    private func textImport(_ notes: [ImportableNote], source: String) -> ImportData {
        let version = ExportFormatVersion.current
        return ImportData(
            version: version, timestamp: Date(), notes: notes,
            metadata: ImportMetadata(
                exportSource: source, exportVersion: version, totalNotes: notes.count,
                hasAudioContent: false, hasMediaContent: false
            )
        )
    }
}
