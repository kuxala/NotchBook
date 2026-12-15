import AVFoundation
import AppKit
import Foundation

/// Automatically resolves a real book cover in priority order:
/// 1. Explicit/local cover file (`cover.jpg`/`cover.png` in the book folder)
/// 2. Embedded MP3 ID3 artwork (`ch-001.mp3`)
/// 3. Cached cover on disk (`~/Library/Application Support/ReadNotch/covers/<slug>.jpg`)
/// 4. Free Open Library & Google Books cover lookup (cached to disk after first fetch)
enum CoverFetcher {
    private static var cacheDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = appSupport
            .appendingPathComponent("ReadNotch", isDirectory: true)
            .appendingPathComponent("covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func slugify(_ title: String) -> String {
        let cleaned = title
            .replacingOccurrences(of: "(Sample)", with: "", options: .caseInsensitive)
            .lowercased()
        let allowed = cleaned.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" }
        let collapsed = String(allowed)
            .split(separator: "-")
            .joined(separator: "-")
        return collapsed.isEmpty ? "book" : String(collapsed.prefix(80))
    }

    static func cachedCoverURL(for title: String) -> URL {
        cacheDirectory.appendingPathComponent("\(slugify(title)).jpg")
    }

    /// Attempts to extract embedded artwork from an MP3 chapter file.
    static func extractEmbeddedArtwork(from audioURL: URL) async -> Data? {
        let asset = AVURLAsset(url: audioURL)
        guard let metadata = try? await asset.load(.commonMetadata) else { return nil }
        for item in metadata where item.commonKey == .commonKeyArtwork {
            if let data = try? await item.load(.dataValue), NSImage(data: data) != nil {
                return data
            }
        }
        return nil
    }

    /// Resolves and caches a real book cover image, returning its local file path.
    static func resolveCoverPath(
        title: String,
        author: String = "",
        firstAudioURL: URL? = nil
    ) async -> String? {
        let cacheURL = cachedCoverURL(for: title)
        if FileManager.default.fileExists(atPath: cacheURL.path),
           NSImage(contentsOfFile: cacheURL.path) != nil {
            return cacheURL.path
        }

        // 1. Try embedded MP3 ID3 artwork first (instant & offline)
        if let audioURL = firstAudioURL,
           let artworkData = await extractEmbeddedArtwork(from: audioURL) {
            try? artworkData.write(to: cacheURL, options: .atomic)
            return cacheURL.path
        }

        // 2. Build clean search queries (full title, then main title before colon/dash)
        let baseTitle = title
            .replacingOccurrences(of: "(Sample)", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let shortTitle = baseTitle
            .components(separatedBy: CharacterSet(charactersIn: ":—–"))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? baseTitle

        let candidates = shortTitle != baseTitle && !shortTitle.isEmpty
            ? [shortTitle, baseTitle]
            : [baseTitle]

        // 3. Try Open Library Covers API (free, no key)
        for queryTitle in candidates {
            if let data = await fetchFromOpenLibrary(title: queryTitle, author: author),
               isValidCover(data) {
                try? data.write(to: cacheURL, options: .atomic)
                return cacheURL.path
            }
        }

        // 4. Fallback to Google Books thumbnails
        for queryTitle in candidates {
            if let data = await fetchFromGoogleBooks(title: queryTitle, author: author),
               isValidCover(data) {
                try? data.write(to: cacheURL, options: .atomic)
                return cacheURL.path
            }
        }

        return nil
    }

    private static func isValidCover(_ data: Data) -> Bool {
        guard let image = NSImage(data: data) else { return false }
        return image.size.width >= 40 && image.size.height >= 40
    }

    // MARK: - Open Library

    private struct OLSearchResponse: Decodable {
        struct Doc: Decodable {
            let cover_i: Int?
        }
        let docs: [Doc]
    }

    private static func fetchFromOpenLibrary(title: String, author: String) async -> Data? {
        var components = URLComponents(string: "https://openlibrary.org/search.json")
        var items = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "fields", value: "cover_i,title")
        ]
        if !author.isEmpty {
            items.append(URLQueryItem(name: "author", value: author))
        }
        components?.queryItems = items
        guard let url = components?.url else { return nil }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            request.setValue("NotchBook/0.1 (macOS)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(OLSearchResponse.self, from: data)
            for doc in decoded.docs {
                guard let coverId = doc.cover_i,
                      let imgURL = URL(string: "https://covers.openlibrary.org/b/id/\(coverId)-L.jpg?default=false") else {
                    continue
                }
                let (imgData, response) = try await URLSession.shared.data(from: imgURL)
                if let http = response as? HTTPURLResponse, http.statusCode == 200, isValidCover(imgData) {
                    return imgData
                }
            }
        } catch {
            return nil
        }
        return nil
    }

    // MARK: - Google Books Fallback

    private struct GBSearchResponse: Decodable {
        struct Item: Decodable {
            struct VolumeInfo: Decodable {
                struct ImageLinks: Decodable {
                    let thumbnail: String?
                    let smallThumbnail: String?
                }
                let imageLinks: ImageLinks?
            }
            let volumeInfo: VolumeInfo?
        }
        let items: [Item]?
    }

    private static func fetchFromGoogleBooks(title: String, author: String) async -> Data? {
        var components = URLComponents(string: "https://www.googleapis.com/books/v1/volumes")
        let q = author.isEmpty ? "intitle:\(title)" : "intitle:\(title)+inauthor:\(author)"
        components?.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "maxResults", value: "3")
        ]
        guard let url = components?.url else { return nil }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(GBSearchResponse.self, from: data)
            for item in decoded.items ?? [] {
                guard let raw = item.volumeInfo?.imageLinks?.thumbnail ?? item.volumeInfo?.imageLinks?.smallThumbnail else {
                    continue
                }
                let httpsURL = raw
                    .replacingOccurrences(of: "http://", with: "https://")
                    .replacingOccurrences(of: "zoom=5", with: "zoom=1")
                guard let imgURL = URL(string: httpsURL) else { continue }
                let (imgData, response) = try await URLSession.shared.data(from: imgURL)
                if let http = response as? HTTPURLResponse, http.statusCode == 200, isValidCover(imgData) {
                    return imgData
                }
            }
        } catch {
            return nil
        }
        return nil
    }
}
