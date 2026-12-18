// App Store and Google Play artwork. All app UI comes from the release demo recordings.
import Foundation
import CoreText
import ImageIO

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func gray(_ level: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(gray: level / 255, alpha: alpha)
}

struct Canvas {
    let ctx: CGContext
    let width, height: CGFloat

    init(_ w: Int, _ h: Int, alpha: Bool = false) {
        width = CGFloat(w)
        height = CGFloat(h)
        let info: CGImageAlphaInfo = alpha ? .premultipliedLast : .noneSkipLast
        ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                        bytesPerRow: w * 4, space: srgb, bitmapInfo: info.rawValue)!
        ctx.interpolationQuality = .high
    }

    func type(_ text: String, at y: CGFloat, size: CGFloat, color: CGFloat,
              bold: Bool, left: CGFloat? = nil) {
        let korean = text.unicodeScalars.contains { $0.value >= 0xAC00 }
        let font = korean ? "AppleSDGothicNeo" : "HelveticaNeue"
        let name = font + (bold ? "-Bold" : "-Medium")
        let attr: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): CTFontCreateWithName(name as CFString, size, nil),
            .init(kCTForegroundColorAttributeName as String): gray(color),
            .init(kCTKernAttributeName as String): -size * (bold ? 0.044 : 0.019)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attr))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let scale = min(1, (width * 0.9) / bounds.width)
        let x = left.map { $0 + scale * bounds.width / 2 } ?? width / 2
        ctx.saveGState()
        ctx.translateBy(x: x, y: height - y)
        ctx.scaleBy(x: scale, y: scale)
        ctx.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    func background(dark: Bool) {
        let colors = dark ? [gray(15), gray(52)] : [gray(249), gray(212)]
        let gradient = CGGradient(colorsSpace: srgb, colors: colors as CFArray, locations: nil)!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height),
                               end: CGPoint(x: width, y: 0), options: [])
    }

    func shot(_ image: CGImage, at rect: CGRect, radius: CGFloat, dark: Bool) {
        let frame = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 42, color: gray(0, dark ? 0.55 : 0.21))
        ctx.setFillColor(gray(30))
        ctx.addPath(frame)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(frame)
        ctx.clip()
        ctx.draw(image, in: rect)
        ctx.restoreGState()
    }

    func save(_ path: String) throws {
        let url = output.appendingPathComponent(path)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
        let png = try Data(contentsOf: url)
        let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
        let saved = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        precondition(saved.width == ctx.width && saved.height == ctx.height)
        precondition(saved.colorSpace?.name == CGColorSpace.sRGB)
        let icon = path == "android/icon.png"
        precondition(png[24] == 8 && png[25] == (icon ? 6 : 2)) // 8-bit RGBA icon, RGB otherwise.
        precondition(png.count < (icon ? 1 : 8) * 1024 * 1024)
        print("\(path) \(saved.width)×\(saved.height)")
    }
}

struct Scene {
    let name: String
    let time: Double?
    let ko, en: (String, String)
    init(_ name: String, _ time: Double?, _ ko: (String, String), _ en: (String, String)) {
        self.name = name
        self.time = time
        self.ko = ko
        self.en = en
    }
}

let android = [
    Scene("year", 24.7, ("하루 한 점, 나의 1년", "한 번 눌러 녹음하고 연속 기록을 쌓으세요"),
          ("A year in dots", "Tap to record and keep your streak going")),
    Scene("write", 4.6, ("떠오른 순간, 바로 메모", "한 줄만 적고 화살표를 누르면 저장돼요"),
          ("Catch a thought", "Write a line and tap the arrow to save")),
    Scene("calendar", 17.1, ("그날의 기록 찾기", "달력에서 날짜를 눌러 보세요"),
          ("Return to a day", "Tap a date to read your notes")),
    Scene("share", 8.9, ("노트를 한 장의 이미지로", "복사해서 원하는 곳에 붙여넣으세요"),
          ("Share a note as an image", "Copy it once and paste it into another app")),
    Scene("sync", 21.6, ("다른 기기에서 이어 쓰기", "GitHub 비공개 저장소로 노트를 동기화하세요"),
          ("Pick up where you left off", "Sync notes through a private GitHub repository"))
]
let macos = [
    Scene("year", 23.9, ("하루 한 점, 나의 1년", "연속 기록과 기념일까지 남은 날을 한눈에"),
          ("A year in dots", "See your streak and count down to important dates")),
    Scene("write", 4.8, ("작업하다 떠오른 생각", "메뉴 막대에서 바로 쓰거나 녹음하세요"),
          ("Catch a thought", "Write or record right from the menu bar")),
    Scene("search", 6.8, ("한 단어로 찾는 기억", "지난 메모를 날짜순으로 보거나 검색하세요"),
          ("Find a thought again", "Search your notes or browse by date")),
    Scene("calendar", 17.8, ("그날의 기록 찾기", "달력에서 날짜를 눌러 보세요"),
          ("Return to a day", "Choose a date to read your notes")),
    Scene("share", 9.0, ("메모를 한 장의 이미지로", "복사해서 원하는 곳에 붙여넣으세요"),
          ("Share a note as an image", "Copy it once and paste it into another app")),
    Scene("sync", 22.65, ("다른 기기에서 이어 쓰기", "연결 파일과 코드로 GitHub 백업에 연결하세요"),
          ("Pick up where you left off", "Use a file and code to link your GitHub backup"))
]

// Filenames correspond to the native PNG captures from tools/demo/ios.py.
let appleMobile = [
    Scene("year", nil, android[0].ko, android[0].en),
    Scene("photo", nil, ("글과 이미지를 함께", "복사한 이미지를 노트에 바로 붙여넣으세요"),
          ("Words and pictures", "Paste a copied image straight into your note")),
    Scene("calendar", nil, android[2].ko, android[2].en),
    Scene("dday", nil, ("기다리는 날까지", "여행과 기념일이 며칠 남았는지 확인하세요"),
          ("Count down to a date", "See how close you are to a trip or anniversary")),
    Scene("composer", nil, ("한 줄로 남기는 오늘", "생각이 떠오른 순간 짧게 적어 두세요"),
          ("A day in one line", "Write it down while it’s fresh"))
]

func readPNG(_ url: URL) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
    }
    return image
}

func capture(_ platform: String, _ name: String, _ time: Double?) throws -> CGImage {
    if let time {
        let video = output.appendingPathComponent("source/\(platform).mp4")
        let extracted = output.appendingPathComponent("source/\(platform)-\(name).png")
        let decoder = Process()
        decoder.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        decoder.arguments = ["ffmpeg", "-loglevel", "error", "-ss", String(time),
                             "-i", video.path, "-frames:v", "1", "-y", extracted.path]
        try decoder.run()
        decoder.waitUntilExit()
        guard decoder.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
        let frame = try readPNG(extracted)
        // Omit the emulator's clipped status bar and gesture area, retaining all app controls.
        if platform == "android" {
            precondition(frame.width == 720 && frame.height == 1600)
            return frame.cropping(to: CGRect(x: 0, y: 58, width: 720, height: 1496))!
        }
        precondition(frame.width == 768 && frame.height == 512)
        return frame
    }
    let native = URL(fileURLWithPath: "build/store-shots/\(platform)/\(name).png")
    let frame = try readPNG(native)
    let sizes = platform == "ipad" ? ["2064x2752", "2048x2732"] :
        ["1320x2868", "1290x2796", "1284x2778", "1260x2736"]
    precondition(sizes.contains("\(frame.width)x\(frame.height)"), "Unexpected \(platform) screenshot size")
    return frame
}

func screenshots(_ platform: String, _ scenes: [Scene]) throws {
    for (index, scene) in scenes.enumerated() {
        let name = String(format: "%02d-", index + 1) + scene.name
        let frame = try capture(platform, name, scene.time)
        let dark = index % 2 == 0
        for (locale, copy) in [("ko-KR", scene.ko), ("en-US", scene.en)] {
            let c: Canvas
            let rect: CGRect
            let radius: CGFloat
            let headline: CGFloat
            switch platform {
            case "android":
                c = Canvas(1080, 1920)
                rect = CGRect(x: 180, y: 80, width: 720, height: 1496)
                radius = 40
                headline = 88
            case "macos":
                c = Canvas(1440, 900)
                rect = CGRect(x: 192, y: 26, width: 1056, height: 704)
                radius = 18
                headline = 53
            default:
                c = Canvas(frame.width, frame.height)
                rect = CGRect(x: c.width * 0.1, y: c.height * 0.036, width: c.width * 0.8, height: c.height * 0.8)
                radius = c.width * (platform == "ipad" ? 0.026 : 0.075)
                headline = min(c.width * 0.083, c.height * 0.041)
            }
            c.background(dark: dark)
            let margin = c.height - rect.maxY
            c.type(copy.0, at: margin * 0.39, size: headline, color: dark ? 255 : 17, bold: true)
            c.type(copy.1, at: margin * 0.71, size: headline * 0.51, color: dark ? 193 : 83, bold: false)
            c.shot(frame, at: rect, radius: radius, dark: dark)
            try c.save("\(platform)/\(locale)/\(name).png")
        }
    }
}

func branding() throws {
    // Use the shared hourglass design at full resolution instead of enlarging the 180px launcher icon.
    let url = URL(fileURLWithPath: "ios/App/Assets.xcassets/AppIcon.appiconset/Icon-1024.png")
    let icon = Canvas(512, 512, alpha: true)
    icon.ctx.draw(try readPNG(url), in: CGRect(x: 0, y: 0, width: 512, height: 512))
    try icon.save("android/icon.png")

    for (locale, lines) in [("ko-KR", ["목소리로 남긴 하루", "점으로 보는 일 년"]),
                            ("en-US", ["A day in your voice", "A year in dots"])] {
        let c = Canvas(1024, 500)
        c.background(dark: true)
        c.type("Teum", at: 194, size: 108, color: 255, bold: true, left: 98)
        for (index, line) in lines.enumerated() {
            c.type(line, at: CGFloat(298 + 45 * index), size: 34, color: 212, bold: false, left: 100)
        }
        // 365 dots, one per day. The brighter dots trace a sound wave.
        for day in 0..<365 {
            let column = day % 25
            let row = day / 25
            let amplitude = [0,0,1,2,1,0,2,4,3,1,3,6,4,2,1,3,4,2,1,0,1,2,1,0,0][column]
            let sound = abs(row - 7) <= amplitude
            c.ctx.setFillColor(gray(sound ? 249 : 81))
            c.ctx.fillEllipse(in: CGRect(x: 515 + column * 17, y: 126 + row * 17, width: 10, height: 10))
        }
        try c.save("android/\(locale)/feature.png")
    }
}

let target = CommandLine.arguments[2]
do {
    if target == "demos" {
        try branding()
        try screenshots("android", android)
        try screenshots("macos", macos)
    } else {
        try screenshots(target, appleMobile)
    }
} catch {
    FileHandle.standardError.write(Data("Rendering \(target) failed. \(error)\n".utf8))
    exit(1)
}
