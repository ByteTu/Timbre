import Compression
import Foundation
import os

private let kugouLogger = Logger(subsystem: "Timbre", category: "Kugou")

/// Built-in cloud lyrics client for Kugou.
struct KugouLyricsClient: Sendable {
    private static let searchURL = "https://songsearch.kugou.com/song_search_v2"
    private static let candidatesURL = "https://lyrics.kugou.com/search"
    private static let downloadURL = "https://lyrics.kugou.com/download"

    private static let cipher: [UInt8] = [
        0x40, 0x47, 0x61, 0x77, 0x5E, 0x32, 0x74, 0x47,
        0x51, 0x36, 0x31, 0x2D, 0xCE, 0xD2, 0x6E, 0x69
    ]

    private let transport: any CloudHTTPTransport
    private let userAgent: String

    init(
        transport: any CloudHTTPTransport = URLSessionCloudTransport(),
        appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.3"
    ) {
        self.transport = transport
        self.userAgent = "Timbre/\(appVersion) (https://github.com/akkva/Timbre)"
    }

    func search(query: CloudLyricsQuery) async throws -> [CloudLyricsCandidate] {
        let title = query.trimmedTitle
        let artist = query.trimmedArtist
        guard !title.isEmpty || !artist.isEmpty else {
            throw CloudLyricsError.emptyQuery
        }

        let primaryKeyword = [artist, title]
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        var songs = try await searchSongs(keyword: primaryKeyword)
        if songs.isEmpty && !title.isEmpty && !artist.isEmpty {
            songs = try await searchSongs(keyword: title)
        }
        guard !songs.isEmpty else { return [] }

        let shortlisted = shortlist(songs: songs, targetDurationSec: query.durationSec, limit: 4)

        var candidates: [CloudLyricsCandidate] = []
        await withTaskGroup(of: [CloudLyricsCandidate].self) { group in
            for song in shortlisted {
                group.addTask {
                    await fetchCandidates(for: song, fallbackQuery: query)
                }
            }
            for await batch in group {
                candidates.append(contentsOf: batch)
            }
        }

        kugouLogger.info("Kugou decoded \(candidates.count) lyric candidates")
        return CloudLyricsScorer.rankAndDeduplicate(candidates, for: query)
    }

    // MARK: - Network Steps

    private func searchSongs(keyword: String) async throws -> [KugouSong] {
        var components = URLComponents(string: Self.searchURL)!
        components.queryItems = [
            URLQueryItem(name: "keyword", value: keyword),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pagesize", value: "20")
        ]
        guard let url = components.url else { return [] }

        let response = try await sendGET(url: url)
        try checkStatus(response: response, label: "Kugou search")

        let decoded = try JSONDecoder().decode(KugouV2SearchResponse.self, from: response.data)
        return (decoded.data?.lists ?? []).filter { !$0.resolvedHash.isEmpty }
    }

    private func fetchCandidates(for song: KugouSong, fallbackQuery: CloudLyricsQuery) async -> [CloudLyricsCandidate] {
        do {
            var lyricCandidates = try await searchLyricCandidatesByHash(for: song)
            if lyricCandidates.isEmpty {
                let titleOnly = song.songname?.trimmingCharacters(in: .whitespacesAndNewlines)
                let kw = (titleOnly?.isEmpty == false ? titleOnly! : fallbackQuery.trimmedTitle)
                if !kw.isEmpty {
                    lyricCandidates = try await searchLyricCandidatesByKeyword(keyword: kw)
                }
            }

            guard !lyricCandidates.isEmpty else { return [] }

            let prioritized = lyricCandidates
                .sorted { ($0.krctype ?? 0) == 2 ? false : ($1.krctype ?? 0) == 2 ? true : false }
                .prefix(2)

            var results: [CloudLyricsCandidate] = []
            for item in prioritized {
                guard let lrc = await downloadAndDecodeLyrics(candidate: item) else {
                    continue
                }
                let durSec = song.durationSec
                let title = (song.songname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let artist = (song.singername ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let candidate = CloudLyricsCandidate(
                    id: "\(CloudLyricsProviderID.kugou):\(song.resolvedHash):\(item.id)",
                    providerID: CloudLyricsProviderID.kugou,
                    sourceName: "Kugou",
                    title: title.isEmpty ? fallbackQuery.trimmedTitle : title,
                    artist: artist.isEmpty ? fallbackQuery.trimmedArtist : artist,
                    album: song.album_name?.trimmingCharacters(in: .whitespacesAndNewlines),
                    durationSec: durSec > 0 ? durSec : fallbackQuery.durationSec,
                    isInstrumental: false,
                    syncedLyrics: lrc,
                    plainLyrics: nil,
                    translatedLyrics: nil
                )
                if candidate.hasUsableContent {
                    results.append(candidate)
                }
            }
            return results
        } catch {
            kugouLogger.warning("fetchCandidates error for \(song.resolvedHash, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private func searchLyricCandidatesByHash(for song: KugouSong) async throws -> [KugouLyricCandidate] {
        var components = URLComponents(string: Self.candidatesURL)!
        let durationMs = Int((song.durationSec * 1000.0).rounded())
        components.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "mobi"),
            URLQueryItem(name: "hash", value: song.resolvedHash),
            URLQueryItem(name: "duration", value: String(durationMs))
        ]
        guard let url = components.url else { return [] }

        let response = try await sendGET(url: url)
        if response.statusCode == 404 { return [] }
        try checkStatus(response: response, label: "Kugou lyric index")

        let decoded = try JSONDecoder().decode(KugouCandidateResponse.self, from: response.data)
        return decoded.candidates ?? []
    }

    private func searchLyricCandidatesByKeyword(keyword: String) async throws -> [KugouLyricCandidate] {
        var components = URLComponents(string: Self.candidatesURL)!
        components.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "mobi"),
            URLQueryItem(name: "keyword", value: keyword)
        ]
        guard let url = components.url else { return [] }

        let response = try await sendGET(url: url)
        if response.statusCode == 404 { return [] }
        try checkStatus(response: response, label: "Kugou keyword lyric index")

        let decoded = try JSONDecoder().decode(KugouCandidateResponse.self, from: response.data)
        return decoded.candidates ?? []
    }

    private func downloadAndDecodeLyrics(candidate: KugouLyricCandidate) async -> String? {
        for fmt in ["lrc", "krc"] {
            var components = URLComponents(string: Self.downloadURL)!
            components.queryItems = [
                URLQueryItem(name: "ver", value: "1"),
                URLQueryItem(name: "client", value: "pc"),
                URLQueryItem(name: "id", value: candidate.id),
                URLQueryItem(name: "accesskey", value: candidate.accesskey),
                URLQueryItem(name: "fmt", value: fmt),
                URLQueryItem(name: "charset", value: "utf8")
            ]
            guard let url = components.url else { continue }

            do {
                let response = try await sendGET(url: url)
                if response.statusCode == 404 { continue }
                try checkStatus(response: response, label: "Kugou lyric download")

                let decoded = try JSONDecoder().decode(KugouDownloadResponse.self, from: response.data)
                guard let rawContent = decoded.content?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawContent.isEmpty else {
                    continue
                }

                if fmt == "lrc" {
                    if let decodedLRC = Self.decodeLRCContent(rawContent), !decodedLRC.isEmpty {
                        return decodedLRC
                    }
                } else {
                    guard let krcText = Self.decodeKRC(base64Content: rawContent) else {
                        continue
                    }
                    if let lrc = Self.convertKRCToLRC(krcText) {
                        return lrc
                    }
                }
            } catch {
                kugouLogger.warning("download error fmt=\(fmt, privacy: .public) id=\(candidate.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        return nil
    }

    private static func decodeLRCContent(_ raw: String) -> String? {
        if raw.contains("[0"), raw.contains(":") {
            return raw
        }
        if let data = Data(base64Encoded: raw, options: .ignoreUnknownCharacters) {
            if let utf8 = String(data: data, encoding: .utf8), utf8.contains("[") {
                return utf8.hasPrefix("\u{FEFF}") ? String(utf8.dropFirst()) : utf8
            }
            if let fallback = LRCParser.decode(data), fallback.contains("[") {
                return fallback
            }
        }
        return nil
    }

    // MARK: - KRC Decode & Convert

    static func decodeKRC(base64Content: String) -> String? {
        guard let packed = Data(base64Encoded: base64Content, options: .ignoreUnknownCharacters),
              packed.count > 4 else {
            return nil
        }

        let body = packed.dropFirst(4)
        var unmasked = Data(count: body.count)
        let cipherCount = cipher.count
        for (idx, byte) in body.enumerated() {
            unmasked[idx] = byte ^ cipher[idx % cipherCount]
        }

        guard let inflated = zlibInflate(unmasked) else { return nil }
        if let utf8 = String(data: inflated, encoding: .utf8) {
            return utf8.hasPrefix("\u{FEFF}") ? String(utf8.dropFirst()) : utf8
        }
        return LRCParser.decode(inflated)
    }

    static func convertKRCToLRC(_ krcText: String) -> String? {
        var lines: [String] = []
        for rawLine in krcText.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("["),
                  let closeBracket = trimmed.firstIndex(of: "]") else {
                continue
            }
            let header = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closeBracket])
            let parts = header.split(separator: ",", maxSplits: 1)
            guard parts.count == 2,
                  let startMs = Double(parts[0].trimmingCharacters(in: .whitespaces)) else {
                continue
            }

            let body = String(trimmed[trimmed.index(after: closeBracket)...])
            let plainLine = stripWordTimestamps(from: body).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !plainLine.isEmpty else { continue }

            let timestamp = CloudLyricsFormatter.formatLRCTimestamp(max(0, startMs / 1000.0))
            lines.append("\(timestamp)\(plainLine)")
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func stripWordTimestamps(from text: String) -> String {
        var result = ""
        var i = text.startIndex
        while i < text.endIndex {
            if text[i] == "<", let close = text[text.index(after: i)...].firstIndex(of: ">") {
                i = text.index(after: close)
            } else {
                result.append(text[i])
                i = text.index(after: i)
            }
        }
        return result
    }

    private static func zlibInflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        var capacity = max(data.count * 4, 4096)
        for _ in 0..<6 {
            var output = Data(count: capacity)
            let decodedCount: Int = data.withUnsafeBytes { srcBuffer in
                guard let srcPtr = srcBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return 0
                }
                return output.withUnsafeMutableBytes { dstBuffer in
                    guard let dstPtr = dstBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                        return 0
                    }
                    return compression_decode_buffer(
                        dstPtr,
                        dstBuffer.count,
                        srcPtr,
                        srcBuffer.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decodedCount > 0 && decodedCount < capacity {
                output.count = decodedCount
                return output
            }
            capacity *= 2
        }
        return nil
    }

    // MARK: - Helpers

    private func shortlist(songs: [KugouSong], targetDurationSec: Double?, limit: Int) -> [KugouSong] {
        guard let targetDurationSec, targetDurationSec.isFinite, targetDurationSec > 0 else {
            return Array(songs.prefix(limit))
        }
        let targetSec = targetDurationSec
        return Array(
            songs.sorted { abs($0.durationSec - targetSec) < abs($1.durationSec - targetSec) }
                .prefix(limit)
        )
    }

    private func sendGET(url: URL) async throws -> HTTPResponseData {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            return try await transport.send(request)
        } catch let err as CloudLyricsError {
            throw err
        } catch {
            throw CloudLyricsError.network(error.localizedDescription)
        }
    }

    private func checkStatus(response: HTTPResponseData, label: String) throws {
        if response.statusCode == 429 || response.statusCode == 503 {
            let retryAfter = response.header("Retry-After")
                .flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            throw CloudLyricsError.rateLimited(retryAfterSeconds: retryAfter)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw CloudLyricsError.network("\(label) HTTP \(response.statusCode)")
        }
    }
}

// MARK: - DTOs

private struct KugouV2SearchResponse: Decodable {
    let data: KugouV2SearchData?
}

private struct KugouV2SearchData: Decodable {
    let lists: [KugouSong]?
}

private struct KugouSong: Decodable {
    let hash: String?
    let FileHash: String?
    let HQFileHash: String?
    let SQFileHash: String?
    let duration: Double?
    let songname: String?
    let singername: String?
    let album_name: String?

    var resolvedHash: String {
        for candidate in [hash, FileHash, HQFileHash, SQFileHash] {
            if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return ""
    }

    var durationSec: Double {
        guard let duration, duration.isFinite, duration > 0 else { return 0 }
        return duration > 10000 ? duration / 1000.0 : duration
    }
}

private struct KugouCandidateResponse: Decodable {
    let candidates: [KugouLyricCandidate]?
}

private struct KugouLyricCandidate: Decodable {
    let id: String
    let accesskey: String
    let krctype: Int?
}

private struct KugouDownloadResponse: Decodable {
    let content: String?
}
