import Foundation

// MARK: - Test Audio Helper

/// Helper for creating valid audio files for testing
enum TestAudioHelper {
    /// Creates a minimal valid M4A file that passes AVFoundation validation
    /// - Parameter at: The URL where the audio file should be created
    /// - Returns: The URL of the created file
    @discardableResult
    static func createValidM4AFile(at url: URL) throws -> URL {
        var audioData = Data()

        // File type box (ftyp) - 32 bytes
        audioData.append(contentsOf: [0x00, 0x00, 0x00, 0x20]) // Size: 32 bytes
        audioData.append(contentsOf: "ftyp".utf8)
        audioData.append(contentsOf: "M4A ".utf8) // Major brand
        audioData.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Minor version
        audioData.append(contentsOf: "M4A ".utf8) // Compatible brand
        audioData.append(contentsOf: "mp42".utf8) // Compatible brand

        // Media data box (mdat) - minimal audio data
        audioData.append(contentsOf: [0x00, 0x00, 0x00, 0x10]) // Size: 16 bytes
        audioData.append(contentsOf: "mdat".utf8)
        audioData.append(contentsOf: [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]) // Dummy audio data

        // Movie box (moov) with minimal track structure
        let moovData = createMinimalMoovBox()
        audioData.append(moovData)

        try audioData.write(to: url)
        return url
    }

    /// Creates a minimal moov box with audio track information
    private static func createMinimalMoovBox() -> Data {
        var moov = Data()

        // moov box header
        let moovSizeOffset = moov.count
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Size placeholder
        moov.append(contentsOf: "moov".utf8)

        // mvhd (movie header) box - minimal version
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x6C]) // Size: 108 bytes
        moov.append(contentsOf: "mvhd".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: Array(repeating: UInt8(0), count: 96)) // Minimal mvhd data

        // trak (track) box for audio
        let trakSizeOffset = moov.count
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Size placeholder
        moov.append(contentsOf: "trak".utf8)

        // tkhd (track header) box
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x5C]) // Size: 92 bytes
        moov.append(contentsOf: "tkhd".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x03]) // Version 0, flags (enabled + in movie)
        moov.append(contentsOf: Array(repeating: UInt8(0), count: 80)) // Minimal tkhd data

        // mdia (media) box
        let mdiaSizeOffset = moov.count
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Size placeholder
        moov.append(contentsOf: "mdia".utf8)

        // mdhd (media header) box
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x20]) // Size: 32 bytes
        moov.append(contentsOf: "mdhd".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: Array(repeating: UInt8(0), count: 20)) // Minimal mdhd data

        // hdlr (handler) box - specify audio
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x21]) // Size: 33 bytes
        moov.append(contentsOf: "hdlr".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Pre-defined
        moov.append(contentsOf: "soun".utf8) // Handler type: sound
        moov.append(contentsOf: Array(repeating: UInt8(0), count: 13)) // Reserved and name

        // minf (media information) box
        let minfSizeOffset = moov.count
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Size placeholder
        moov.append(contentsOf: "minf".utf8)

        // smhd (sound media header) box
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x10]) // Size: 16 bytes
        moov.append(contentsOf: "smhd".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Balance and reserved

        // dinf (data information) box
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x24]) // Size: 36 bytes
        moov.append(contentsOf: "dinf".utf8)
        // dref (data reference) box
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x1C]) // Size: 28 bytes
        moov.append(contentsOf: "dref".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // Entry count: 1
        // url box (self-contained)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x0C]) // Size: 12 bytes
        moov.append(contentsOf: "url ".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // Version 0, flags (self-contained)

        // stbl (sample table) box
        let stblSizeOffset = moov.count
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Size placeholder
        moov.append(contentsOf: "stbl".utf8)

        // stsd (sample description) box with audio format
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x67]) // Size: 103 bytes
        moov.append(contentsOf: "stsd".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // Entry count: 1
        // mp4a audio sample entry
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x57]) // Size: 87 bytes
        moov.append(contentsOf: "mp4a".utf8)
        moov.append(contentsOf: Array(repeating: UInt8(0), count: 6)) // Reserved
        moov.append(contentsOf: [0x00, 0x01]) // Data reference index
        moov.append(contentsOf: Array(repeating: UInt8(0), count: 8)) // Reserved
        moov.append(contentsOf: [0x00, 0x02]) // Channel count: 2
        moov.append(contentsOf: [0x00, 0x10]) // Sample size: 16
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Reserved
        moov.append(contentsOf: [0xAC, 0x44, 0x00, 0x00]) // Sample rate: 44100 Hz
        // esds box (elementary stream descriptor)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x33]) // Size: 51 bytes
        moov.append(contentsOf: "esds".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: Array(repeating: UInt8(0), count: 39)) // Minimal esds data

        // stts (time-to-sample) box
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x18]) // Size: 24 bytes
        moov.append(contentsOf: "stts".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // Entry count: 1
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // Sample count: 1
        moov.append(contentsOf: [0x00, 0x00, 0x04, 0x00]) // Sample delta: 1024

        // stsc (sample-to-chunk) box
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x1C]) // Size: 28 bytes
        moov.append(contentsOf: "stsc".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // Entry count: 1
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // First chunk: 1
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // Samples per chunk: 1
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // Sample description index: 1

        // stsz (sample size) box
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x14]) // Size: 20 bytes
        moov.append(contentsOf: "stsz".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x08]) // Sample size: 8
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // Sample count: 1

        // stco (chunk offset) box
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x14]) // Size: 20 bytes
        moov.append(contentsOf: "stco".utf8)
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // Version and flags
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // Entry count: 1
        moov.append(contentsOf: [0x00, 0x00, 0x00, 0x30]) // Chunk offset: 48 (after ftyp + mdat header)

        // Update box sizes
        let stblSize = moov.count - stblSizeOffset
        moov.replaceSubrange(stblSizeOffset ..< stblSizeOffset + 4, with: withUnsafeBytes(of: UInt32(stblSize).bigEndian) { Data($0) })

        let minfSize = moov.count - minfSizeOffset
        moov.replaceSubrange(minfSizeOffset ..< minfSizeOffset + 4, with: withUnsafeBytes(of: UInt32(minfSize).bigEndian) { Data($0) })

        let mdiaSize = moov.count - mdiaSizeOffset
        moov.replaceSubrange(mdiaSizeOffset ..< mdiaSizeOffset + 4, with: withUnsafeBytes(of: UInt32(mdiaSize).bigEndian) { Data($0) })

        let trakSize = moov.count - trakSizeOffset
        moov.replaceSubrange(trakSizeOffset ..< trakSizeOffset + 4, with: withUnsafeBytes(of: UInt32(trakSize).bigEndian) { Data($0) })

        let moovSize = moov.count - moovSizeOffset
        moov.replaceSubrange(moovSizeOffset ..< moovSizeOffset + 4, with: withUnsafeBytes(of: UInt32(moovSize).bigEndian) { Data($0) })

        return moov
    }
}
