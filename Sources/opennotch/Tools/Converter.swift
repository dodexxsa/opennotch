import AppKit
import AVFoundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Turns files into other formats, with what macOS has built in, and with ffmpeg where that is installed.
enum Converter {
    struct Problem: LocalizedError { var errorDescription: String?; init(_ s: String) { errorDescription = s } }
    static let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/opt/local/bin/ffmpeg"].first { FileManager.default.isExecutableFile(atPath: $0) }
    static let pictures: Set = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "bmp", "webp", "avif", "dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2", "psd", "icns", "ico", "tga", "jp2", "exr", "svg"]
    static let documents: Set = ["txt", "text", "rtf", "rtfd", "html", "htm", "doc", "docx", "odt", "webarchive", "md", "markdown"]
    static let sounds: Set = ["mp3", "m4a", "aac", "wav", "aiff", "aif", "caf", "flac", "ogg", "opus", "wma", "m4b"], videos: Set = ["mp4", "mov", "m4v", "mkv", "webm", "avi", "mpg", "mpeg", "wmv", "flv", "3gp", "ts"]
    static let archives: Set = ["zip", "tar", "tgz", "gz", "bz2", "xz", "7z", "rar", "cbz", "cbr", "jar", "iso"]
    private static let native: Set = ["mp4", "mov", "m4v"], nativeSound: Set = ["mp3", "m4a", "aac", "wav", "aiff", "aif", "caf", "flac", "m4b"]
    static let unpack = "unpacked"

    static func ext(_ u: URL) -> String { u.path.lowercased().hasSuffix(".tar.gz") ? "tgz" : u.pathExtension.lowercased() }
    static func isFolder(_ u: URL) -> Bool { (try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])).map { $0.isDirectory == true && $0.isPackage != true } ?? false }
    /// Everything this file can sensibly become.
    static func targets(_ u: URL) -> [String] {
        let e = ext(u); var t: [String]
        if isFolder(u) { return ["zip", "tar", "tgz"] }
        if pictures.contains(e) { t = ["png", "jpg", "heic", "tiff", "gif", "bmp", "pdf", "avif", "icns", "ico", "jp2"] }
        else if e == "pdf" { t = ["png", "jpg", "txt", "rtf", "docx"] }
        else if documents.contains(e) { t = ["pdf", "docx", "rtf", "html", "txt", "odt", "doc"] }
        else if sounds.contains(e) { guard nativeSound.contains(e) || ffmpeg != nil else { return [] }; t = ["m4a", "wav", "aiff", "flac", "caf"] + (ffmpeg != nil ? ["mp3", "ogg", "opus"] : []) }
        else if videos.contains(e) { guard native.contains(e) || ffmpeg != nil else { return [] }; t = ["mp4", "mov", "m4v", "gif", "m4a"] + (ffmpeg != nil ? ["webm", "mkv", "avi", "mp3", "wav"] : []) }
        else if ["json", "csv", "tsv", "plist"].contains(e) { t = ["json", "csv", "plist"] }
        else if ["srt", "vtt"].contains(e) { t = ["srt", "vtt", "txt"] }
        else if archives.contains(e) { t = [unpack, "zip", "tar", "tgz"] }
        else { return [] }
        let same = ["jpeg": "jpg", "tif": "tiff", "heif": "heic", "aif": "aiff", "htm": "html", "text": "txt", "gz": "tgz"][e] ?? e
        return t.filter { $0 != same }
    }
    /// Formats all the files can become.
    static func shared(_ u: [URL]) -> [String] { guard let f = u.first else { return [] }; return targets(f).filter { t in u.allSatisfy { targets($0).contains(t) } } }

    static func free(_ folder: URL, _ name: String, _ ext: String) -> URL {
        var u = folder.appending(path: ext.isEmpty ? name : "\(name).\(ext)"), n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = folder.appending(path: ext.isEmpty ? "\(name) \(n)" : "\(name) \(n).\(ext)"); n += 1 }; return u }
    /// Works in a private folder first, so a failed conversion leaves nothing behind and nothing is ever overwritten.
    static func convert(_ u: URL, to t: String, quality q: Double = 0.85, into folder: URL? = nil) async throws -> URL {
        let f = FileManager.default, work = f.temporaryDirectory.appending(path: "opennotch-\(UUID().uuidString)"); try f.createDirectory(at: work, withIntermediateDirectories: true); defer { try? f.removeItem(at: work) }
        let e = ext(u); var base = u.deletingPathExtension().lastPathComponent; if e == "tgz", base.lowercased().hasSuffix(".tar") { base = String(base.dropLast(4)) }
        let out = work.appending(path: t == unpack ? base : "\(base).\(t)")
        if isFolder(u) { try archive(u, out, t) }
        else if pictures.contains(e) { try await Task.detached { try picture(u, out, t, q) }.value }
        else if e == "pdf" { try await pdf(u, out, t, q) }
        else if documents.contains(e) { try await document(u, out, t, work) }
        else if sounds.contains(e) { try await sound(u, out, t) }
        else if videos.contains(e) { try await video(u, out, t, q) }
        else if ["json", "csv", "tsv", "plist"].contains(e) { try data(u, out, t) }
        else if ["srt", "vtt"].contains(e) { try subtitles(u, out, t) }
        else if archives.contains(e) { let d = t == unpack ? out : work.appending(path: "in"); try f.createDirectory(at: d, withIntermediateDirectories: true); try run("/usr/bin/bsdtar", ["-xf", u.path, "-C", d.path]); if t != unpack { try archive(d, out, t, contents: true) } }
        else { throw Problem(T("This file cannot be converted")) }
        guard f.fileExists(atPath: out.path) else { throw Problem(T("Nothing came out of the conversion")) }
        var to = folder ?? u.deletingLastPathComponent(); if !f.isWritableFile(atPath: to.path) { to = .downloadsDirectory }
        let end = free(to, base, isFolder(out) ? "" : t); try f.moveItem(at: out, to: end); return end
    }
    @discardableResult private static func run(_ exe: String, _ a: [String]) throws -> Data {
        let p = Process(), o = Pipe(), e = Pipe(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = a; p.standardOutput = o; p.standardError = e; p.standardInput = FileHandle.nullDevice; p.qualityOfService = .userInitiated
        var err = Data(); let g = DispatchGroup(); g.enter(); DispatchQueue.global().async { err = e.fileHandleForReading.readDataToEndOfFile(); g.leave() }
        try p.run(); let d = o.fileHandleForReading.readDataToEndOfFile(); g.wait(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Problem(String(decoding: err, as: UTF8.self).split(separator: "\n").last.map(String.init) ?? T("The conversion failed")) }; return d
    }
    private static func off(_ exe: String, _ a: [String]) async throws { try await Task.detached { _ = try run(exe, a) }.value }

    // MARK: Pictures

    private static func load(_ u: URL) throws -> CGImage {
        if ext(u) != "svg", let s = CGImageSourceCreateWithURL(u as CFURL, nil), CGImageSourceGetCount(s) > 0 {
            let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], side = max(p?[kCGImagePropertyPixelWidth] as? Int ?? 0, p?[kCGImagePropertyPixelHeight] as? Int ?? 0)
            // Applies the camera's rotation note, which not every format can carry.
            if side > 0, let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary) { return i } }
        guard let n = NSImage(contentsOf: u), n.size.width > 0 else { throw Problem(T("That picture could not be opened")) }
        let k = max(1, 1024 / max(n.size.width, n.size.height)); var r = CGRect(x: 0, y: 0, width: n.size.width * k, height: n.size.height * k)
        guard let c = n.cgImage(forProposedRect: &r, context: nil, hints: nil) else { throw Problem(T("That picture could not be opened")) }; return c
    }
    private static func redraw(_ i: CGImage, _ w: Int, _ h: Int, white: Bool, fit: Bool = false) throws -> CGImage {
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: (white ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue) else { throw Problem(T("The picture is too large")) }
        var r = CGRect(x: 0, y: 0, width: w, height: h); if white { c.setFillColor(.white); c.fill(r) }
        if fit { let k = min(Double(w) / Double(i.width), Double(h) / Double(i.height)); r = .init(x: (Double(w) - Double(i.width) * k) / 2, y: (Double(h) - Double(i.height) * k) / 2, width: Double(i.width) * k, height: Double(i.height) * k) }
        c.interpolationQuality = .high; c.draw(i, in: r); guard let o = c.makeImage() else { throw Problem(T("The conversion failed")) }; return o
    }
    private static let types = ["png": "public.png", "jpg": "public.jpeg", "heic": "public.heic", "tiff": "public.tiff", "gif": "com.compuserve.gif", "bmp": "com.microsoft.bmp", "avif": "public.avif", "icns": "com.apple.icns", "ico": "com.microsoft.ico", "jp2": "public.jpeg-2000"]
    private static func picture(_ u: URL, _ out: URL, _ t: String, _ q: Double) throws { try write(load(u), out, t, q) }
    private static func write(_ i: CGImage, _ out: URL, _ t: String, _ q: Double) throws {
        if t == "pdf" {
            var box = CGRect(x: 0, y: 0, width: i.width, height: i.height); guard let c = CGContext(out as CFURL, mediaBox: &box, nil) else { throw Problem(T("The conversion failed")) }
            c.beginPDFPage(nil); c.draw(i, in: box); c.endPDFPage(); c.closePDF(); return }
        var pics = [i]
        switch t { case "jpg", "bmp": pics = [try redraw(i, i.width, i.height, white: true)]; case "icns": pics = try [1024, 512, 256, 128, 32, 16].map { try redraw(i, $0, $0, white: false, fit: true) }; case "ico": pics = try [256, 48, 32, 16].map { try redraw(i, $0, $0, white: false, fit: true) }; case "avif", "heic", "gif", "jp2": pics = [try redraw(i, i.width, i.height, white: false)]; default: break }
        guard let type = types[t], let d = CGImageDestinationCreateWithURL(out as CFURL, type as CFString, pics.count, nil) else { throw Problem(T("This Mac cannot write %@ files", t.uppercased())) }
        for p in pics { CGImageDestinationAddImage(d, p, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary) }
        guard CGImageDestinationFinalize(d) else { throw Problem(T("This Mac cannot write %@ files", t.uppercased())) }
    }

    // MARK: PDF and documents

    private static func pdf(_ u: URL, _ out: URL, _ t: String, _ q: Double) async throws {
        guard let d = PDFDocument(url: u), d.pageCount > 0, !d.isLocked else { throw Problem(T("That PDF could not be opened")) }
        if ["txt", "rtf", "docx"].contains(t) {
            guard let s = d.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Problem(T("This PDF holds pictures of text. Use Text from image instead.")) }
            if t == "txt" { try s.write(to: out, atomically: true, encoding: .utf8); return }
            let a = NSMutableAttributedString(); for k in 0..<d.pageCount { if let x = d.page(at: k)?.attributedString { a.append(x); a.append(.init(string: "\n")) } }
            try a.data(from: .init(location: 0, length: a.length), documentAttributes: [.documentType: t == "rtf" ? NSAttributedString.DocumentType.rtf : .officeOpenXML]).write(to: out); return }
        func image(_ n: Int) throws -> CGImage {
            let p = d.page(at: n)!, b = p.bounds(for: .cropBox), k = min(2.0, 5000 / max(b.width, b.height)), turned = p.rotation % 180 != 0, w = Int((turned ? b.height : b.width) * k), h = Int((turned ? b.width : b.height) * k)
            guard let c = CGContext(data: nil, width: max(1, w), height: max(1, h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Problem(T("The picture is too large")) }
            c.setFillColor(.white); c.fill(.init(x: 0, y: 0, width: w, height: h)); c.scaleBy(x: k, y: k); p.draw(with: .cropBox, to: c); return c.makeImage()! }
        if d.pageCount == 1 { try write(image(0), out, t, q); return }
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) // several pages: a folder of pictures
        for n in 0..<d.pageCount { try autoreleasepool { try write(image(n), out.appending(path: String(format: "Page %0\(String(d.pageCount).count)d.%@", n + 1, t)), t, q) } }
    }
    private static func document(_ u: URL, _ out: URL, _ t: String, _ work: URL) async throws {
        var from = u
        if ["md", "markdown"].contains(ext(u)) { from = work.appending(path: "in.html"); try markdown(String(contentsOf: u, encoding: .utf8)).write(to: from, atomically: true, encoding: .utf8); if t == "html" { try FileManager.default.copyItem(at: from, to: out); return } }
        guard t == "pdf" else { try await off("/usr/bin/textutil", ["-convert", t, "-noload", "-encoding", "UTF-8", "-output", out.path, from.path] + (ext(from) == "txt" ? ["-inputencoding", "UTF-8"] : [])); return }
        let rtf = work.appending(path: "in.rtfd"); try await off("/usr/bin/textutil", ["-convert", "rtfd", "-noload", "-output", rtf.path, from.path] + (ext(from) == "txt" ? ["-inputencoding", "UTF-8"] : []))
        try await MainActor.run {
            guard let a = try? NSAttributedString(url: rtf, options: [:], documentAttributes: nil) else { throw Problem(T("That document could not be opened")) }
            let i = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: out]); i.topMargin = 56; i.bottomMargin = 56; i.leftMargin = 56; i.rightMargin = 56; i.horizontalPagination = .fit; i.verticalPagination = .automatic; i.isVerticallyCentered = false
            let v = NSTextView(frame: .init(x: 0, y: 0, width: i.paperSize.width - 112, height: 100)); v.appearance = NSAppearance(named: .aqua); v.textStorage?.setAttributedString(a); v.isVerticallyResizable = true; if let c = v.textContainer { v.layoutManager?.ensureLayout(for: c) }; v.sizeToFit()
            let o = NSPrintOperation(view: v, printInfo: i); o.showsPrintPanel = false; o.showsProgressPanel = false; guard o.run() else { throw Problem(T("The conversion failed")) }
        }
    }
    /// Headings, lists, quotes, code, links, bold and italic: what notes use.
    static func markdown(_ s: String) -> String {
        func esc(_ t: String) -> String { t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        func inline(_ t: String) -> String { var r = esc(t); for (p, w) in [("`([^`]+)`", "<code>$1</code>"), (#"!\[([^\]]*)\]\(([^)\s]+)\)"#, "$1"), (#"\[([^\]]+)\]\(([^)\s]+)\)"#, "<a href=\"$2\">$1</a>"), (#"\*\*(.+?)\*\*"#, "<b>$1</b>"), (#"(?<!\w)__(.+?)__(?!\w)"#, "<b>$1</b>"), (#"\*(?!\s)(.+?)\*"#, "<i>$1</i>"), (#"(?<!\w)_(.+?)_(?!\w)"#, "<i>$1</i>"), ("~~(.+?)~~", "<s>$1</s>")] { r = r.replacingOccurrences(of: p, with: w, options: .regularExpression) }; return r }
        var o = "<html><head><meta charset=\"utf-8\"><style>body{font:13px -apple-system,Helvetica}code,pre{font-family:Menlo;font-size:12px}</style></head><body>\n", list = "", para: [String] = [], code = false
        func flush() { if !para.isEmpty { o += "<p>\(para.map(inline).joined(separator: "<br>"))</p>\n"; para = [] } }
        func lists(_ k: String) { if list != k { if !list.isEmpty { o += "</\(list)>\n" }; if !k.isEmpty { o += "<\(k)>\n" }; list = k } }
        for l in s.components(separatedBy: .newlines) {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") { flush(); lists(""); o += code ? "</pre>\n" : "<pre>"; code.toggle(); continue }
            if code { o += esc(l) + "\n"; continue }
            if t.isEmpty { flush(); lists(""); continue }
            if let r = t.range(of: #"^#{1,6} "#, options: .regularExpression) { flush(); lists(""); let n = t.distance(from: r.lowerBound, to: r.upperBound) - 1; o += "<h\(n)>\(inline(String(t[r.upperBound...])))</h\(n)>\n" }
            else if let r = t.range(of: #"^[-*+] "#, options: .regularExpression) { flush(); lists("ul"); o += "<li>\(inline(String(t[r.upperBound...]).replacingOccurrences(of: "[ ] ", with: "☐ ").replacingOccurrences(of: "[x] ", with: "☑ ")))</li>\n" }
            else if let r = t.range(of: #"^\d+[.)] "#, options: .regularExpression) { flush(); lists("ol"); o += "<li>\(inline(String(t[r.upperBound...])))</li>\n" }
            else if t.range(of: #"^(-{3,}|\*{3,}|_{3,})$"#, options: .regularExpression) != nil { flush(); lists(""); o += "<hr>\n" }
            else if t.hasPrefix("> ") { flush(); lists(""); o += "<blockquote>\(inline(String(t.dropFirst(2))))</blockquote>\n" } else { lists(""); para.append(t) }
        }
        flush(); lists(""); return o + (code ? "</pre>" : "") + "</body></html>"
    }

    // MARK: Sound and video

    private static func sound(_ u: URL, _ out: URL, _ t: String) async throws {
        let f = ["m4a": ["-f", "m4af", "-d", "aac", "-b", "192000"], "wav": ["-f", "WAVE", "-d", "LEI16"], "aiff": ["-f", "AIFF", "-d", "BEI16"], "caf": ["-f", "caff", "-d", "LEI16"], "flac": ["-f", "flac", "-d", "flac"]]
        if nativeSound.contains(ext(u)), let a = f[t] { try await off("/usr/bin/afconvert", [u.path, out.path] + a); return }
        try await ff(u, out, t, 0.85)
    }
    private static func ff(_ u: URL, _ out: URL, _ t: String, _ q: Double) async throws {
        guard let ffmpeg else { throw Problem(T("This one needs ffmpeg, which is not installed")) }
        let a: [String] = switch t { case "mp3": ["-vn", "-q:a", "2"]; case "ogg": ["-vn", "-c:a", "libvorbis", "-q:a", "6"]; case "opus": ["-vn", "-c:a", "libopus", "-b:a", "128k"]; case "webm": ["-c:v", "libvpx-vp9", "-crf", "\(Int(48 - q * 20))", "-b:v", "0", "-row-mt", "1", "-cpu-used", "4", "-c:a", "libopus"]; case "m4a": ["-vn", "-c:a", "aac", "-b:a", "192k"]; case "wav", "aiff", "flac", "caf": ["-vn"]; case "avi": ["-c:v", "mpeg4", "-q:v", "4", "-c:a", "libmp3lame"]
            default: ["-c:v", "h264_videotoolbox", "-q:v", "\(Int(q * 75))", "-pix_fmt", "yuv420p", "-c:a", "aac"] }
        try await off(ffmpeg, ["-nostdin", "-loglevel", "error", "-i", u.path] + a + [out.path])
    }
    private static func video(_ u: URL, _ out: URL, _ t: String, _ q: Double) async throws {
        let asset = AVURLAsset(url: u), readable = native.contains(ext(u)) ? ((try? await asset.load(.isReadable)) ?? false) : false
        if t == "gif" { if readable { try await gif(asset, out) } else { let mid = out.deletingPathExtension().appendingPathExtension("mp4"); try await ff(u, mid, "mp4", q); try await gif(AVURLAsset(url: mid), out); try? FileManager.default.removeItem(at: mid) }; return }
        guard readable, ["mp4", "mov", "m4v", "m4a"].contains(t) else { try await ff(u, out, t, q); return }
        if t == "m4a", try await asset.loadTracks(withMediaType: .audio).isEmpty { throw Problem(T("This video has no sound")) }
        let preset = t == "m4a" ? AVAssetExportPresetAppleM4A : q > 0.9 ? AVAssetExportPresetHighestQuality : q > 0.6 ? AVAssetExportPreset1920x1080 : AVAssetExportPreset1280x720
        guard let x = AVAssetExportSession(asset: asset, presetName: preset) else { throw Problem(T("The conversion failed")) }
        x.shouldOptimizeForNetworkUse = true; try await x.export(to: out, as: t == "mov" ? .mov : t == "m4v" ? .m4v : t == "m4a" ? .m4a : .mp4)
    }
    private static func gif(_ a: AVAsset, _ out: URL) async throws {
        let s = try await a.load(.duration).seconds; guard s > 0 else { throw Problem(T("The conversion failed")) }
        let fps = s > 30 ? 6.0 : 10.0, n = min(300, max(1, Int(s * fps))), g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true; g.maximumSize = .init(width: 480, height: 480); g.requestedTimeToleranceBefore = .init(value: 1, timescale: 20); g.requestedTimeToleranceAfter = .init(value: 1, timescale: 20)
        guard let d = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, n, nil) else { throw Problem(T("The conversion failed")) }
        CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for i in 0..<n { let f = try await g.image(at: .init(seconds: Double(i) / Double(n) * s, preferredTimescale: 600)).image; CGImageDestinationAddImage(d, f, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: s / Double(n)]] as CFDictionary) }
        guard CGImageDestinationFinalize(d) else { throw Problem(T("The conversion failed")) }
    }

    // MARK: Data, subtitles, archives

    static func csv(_ s: String, _ sep: Character = ",") -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false; let c = Array(s.replacingOccurrences(of: "\r\n", with: "\n")); var i = 0
        while i < c.count { let x = c[i]
            if quoted { if x == "\"" { if i + 1 < c.count, c[i + 1] == "\"" { cell.append("\""); i += 1 } else { quoted = false } } else { cell.append(x) } }
            else if x == "\"" { quoted = true } else if x == sep { row.append(cell); cell = "" } else if x == "\n" { row.append(cell); rows.append(row); row = []; cell = "" } else { cell.append(x) }
            i += 1 }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }; return rows.filter { $0 != [""] }
    }
    private static func data(_ u: URL, _ out: URL, _ t: String) throws {
        let d = try Data(contentsOf: u), e = ext(u); var v: Any
        switch e {
        case "json": v = try JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed)
        case "plist": v = try PropertyListSerialization.propertyList(from: d, format: nil)
        default: let s = String(data: d, encoding: .utf8) ?? String(decoding: d, as: UTF8.self), r = csv(s, e == "tsv" ? "\t" : !s.prefix(400).contains(",") && s.prefix(400).contains(";") ? ";" : ","); guard let h = r.first else { throw Problem(T("The file is empty")) }
            v = r.dropFirst().map { row in Dictionary(zip(h, row + Array(repeating: "", count: max(0, h.count - row.count))), uniquingKeysWith: { a, _ in a }) } }
        func plain(_ x: Any, nulls: Bool) -> Any? { switch x { case let a as [Any]: a.compactMap { plain($0, nulls: nulls) }; case let m as [String: Any]: m.compactMapValues { plain($0, nulls: nulls) }; case is NSNull: nulls ? x : nil; case let d as Date: nulls ? d.ISO8601Format() : d; case let d as Data: nulls ? d.base64EncodedString() : d; default: x } }
        switch t {
        case "json": try JSONSerialization.data(withJSONObject: plain(v, nulls: true) ?? [], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]).write(to: out)
        case "plist": try PropertyListSerialization.data(fromPropertyList: plain(v, nulls: false) ?? [], format: .xml, options: 0).write(to: out)
        default:
            if let m = v as? [String: Any] { v = m.values.compactMap { $0 as? [[String: Any]] }.first ?? [m] }; guard let rows = v as? [Any], !rows.isEmpty else { throw Problem(T("Only lists can become CSV")) }
            let maps = rows.map { $0 as? [String: Any] ?? ["value": $0] }; var head: [String] = []; for m in maps { for k in m.keys.sorted() where !head.contains(k) { head.append(k) } }
            func cell(_ x: Any?) -> String { var s = ""; switch x { case nil, is NSNull: break; case let n as NSNumber where CFGetTypeID(n) == CFBooleanGetTypeID(): s = n.boolValue ? "true" : "false"; case let a where a is [Any] || a is [String: Any]: s = (try? JSONSerialization.data(withJSONObject: a!, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) } ?? ""; default: s = "\(x!)" }
                return s.contains(where: { ",\"\n".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s }
            try ([head.map { cell($0) }] + maps.map { m in head.map { cell(m[$0]) } }).map { $0.joined(separator: ",") }.joined(separator: "\n").appending("\n").write(to: out, atomically: true, encoding: .utf8)
        }
    }
    private static func subtitles(_ u: URL, _ out: URL, _ t: String) throws {
        var s = try String(contentsOf: u, encoding: .utf8).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{FEFF}", with: ""); let time = #"(\d\d:\d\d:\d\d)[,.](\d{3})"#
        if t == "txt" { s = s.components(separatedBy: "\n").filter { !$0.contains("-->") && Int($0.trimmingCharacters(in: .whitespaces)) == nil && !$0.hasPrefix("WEBVTT") }.joined(separator: "\n").replacingOccurrences(of: "\n{2,}", with: "\n", options: .regularExpression) }
        else if t == "vtt" { s = "WEBVTT\n\n" + s.replacingOccurrences(of: time, with: "$1.$2", options: .regularExpression) }
        else { s = s.replacingOccurrences(of: #"(?<![\d:])(\d\d:\d\d\.\d{3})"#, with: "00:$1", options: .regularExpression).replacingOccurrences(of: time, with: "$1,$2", options: .regularExpression)
            let b = s.components(separatedBy: "\n\n").filter { $0.contains("-->") }.map { x in let l = x.components(separatedBy: "\n"); return l[l.firstIndex { $0.contains("-->") }!...].joined(separator: "\n").trimmingCharacters(in: .newlines) }; s = b.enumerated().map { "\($0.offset + 1)\n\($0.element)\n" }.joined(separator: "\n") }
        try s.write(to: out, atomically: true, encoding: .utf8)
    }
    private static func archive(_ u: URL, _ out: URL, _ t: String, contents: Bool = false) throws {
        try run("/usr/bin/bsdtar", (t == "zip" ? ["-c", "--format", "zip"] : t == "tgz" ? ["-cz"] : ["-c"]) + ["-f", out.path, "-C", contents ? u.path : u.deletingLastPathComponent().path, contents ? "." : u.lastPathComponent])
    }
}

@MainActor final class ConvertQueue: ObservableObject {
    @Published var files: [URL] = []
    @Published private(set) var running = false
    @Published private(set) var made: [URL] = []
    @Published private(set) var problems: [String] = []
    func take(_ u: [URL]) { files = u; made = []; problems = [] }
    func convert(to t: String) {
        guard !running, !files.isEmpty else { return }; running = true; made = []; problems = []; let list = files, q = Prefs.shared.c.convertQuality
        Task {
            for f in list { do { made.append(try await Converter.convert(f, to: t, quality: q)) } catch { problems.append("\(f.lastPathComponent): \(error.localizedDescription)") } }
            running = false; if Prefs.shared.c.convertToShelf { AppModel.shared.shelf.add(made) }
        }
    }
}
