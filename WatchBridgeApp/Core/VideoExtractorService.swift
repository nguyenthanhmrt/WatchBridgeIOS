import Foundation

/// Resolves YouTube (videos & Shorts) and TikTok links into AVPlayer-compatible MP4 / HLS streams
/// on iPhone iOS 15.8 so Apple Watch (watchOS 26.5) can play them natively via AVKit VideoPlayer.
final class VideoExtractorService {
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 18
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 15_8 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.6 Mobile/15E148 Safari/604.1"
        ]
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - Unified Resolver

    func resolve(
        urlString: String,
        relayServer: LocalVideoRelayServer,
        completion: @escaping (Result<VideoStreamPayload, Error>) -> Void
    ) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(.failure(ExtractorError.invalidURL))
            return
        }

        if let ytID = extractYouTubeID(from: trimmed) {
            let isShort = trimmed.lowercased().contains("/shorts/")
            resolveYouTube(videoID: ytID, isShort: isShort, relayServer: relayServer, completion: completion)
        } else if trimmed.lowercased().contains("tiktok.com") {
            resolveTikTok(urlString: trimmed, relayServer: relayServer, completion: completion)
        } else if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            let direct = VideoStreamPayload(
                platform: .directURL,
                title: URL(string: trimmed)?.lastPathComponent ?? "Video trực tiếp",
                author: URL(string: trimmed)?.host ?? "Stream",
                streamURL: trimmed,
                isVertical: false
            )
            completion(.success(direct))
        } else {
            completion(.failure(ExtractorError.unsupportedLink))
        }
    }

    // MARK: - YouTube Search (Zero-Dependency Web Scraping of ytInitialData)

    func searchYouTube(query: String, completion: @escaping ([VideoSearchItem]) -> Void) {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: "https://www.youtube.com/results?search_query=\(encoded)") else {
            completion([])
            return
        }

        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        req.setValue("vi-VN,vi;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")

        session.dataTask(with: req) { data, _, _ in
            guard let data = data, let html = String(data: data, encoding: .utf8) else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let parsed = Self.parseYouTubeSearchHTML(html)
            DispatchQueue.main.async { completion(parsed) }
        }.resume()
    }

    // MARK: - YouTube InnerTube Stream Resolver (iOS Client -> Direct HLS / MP4)

    func resolveYouTube(
        videoID: String,
        isShort: Bool,
        relayServer: LocalVideoRelayServer,
        completion: @escaping (Result<VideoStreamPayload, Error>) -> Void
    ) {
        guard let endpoint = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            completion(.failure(ExtractorError.invalidURL))
            return
        }

        let body: [String: Any] = [
            "videoId": videoID,
            "context": [
                "client": [
                    "clientName": "IOS",
                    "clientVersion": "19.29.1",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone14,3",
                    "hl": "vi",
                    "gl": "VN"
                ]
            ]
        ]

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("com.google.ios.youtube/19.29.1 (iPhone14,3; U; CPU iOS 15_8 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        session.dataTask(with: req) { data, _, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let streamingData = json["streamingData"] as? [String: Any] else {
                DispatchQueue.main.async { completion(.failure(ExtractorError.streamUnavailable)) }
                return
            }

            let details = json["videoDetails"] as? [String: Any]
            let title = (details?["title"] as? String) ?? "YouTube Video"
            let author = (details?["author"] as? String) ?? "YouTube"
            let duration = Double((details?["lengthSeconds"] as? String) ?? "0") ?? 0
            let thumb = "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg"

            // Prefer HLS manifest (native AVPlayer adaptive bitrate on Apple Watch) or progressive MP4 (itag 18 = 360p)
            var chosenURL: String?
            if let hls = streamingData["hlsManifestUrl"] as? String, !hls.isEmpty {
                chosenURL = hls
            } else if let formats = streamingData["formats"] as? [[String: Any]] {
                let mp4s = formats.compactMap { fmt -> (height: Int, url: String)? in
                    guard let u = fmt["url"] as? String else { return nil }
                    let h = fmt["height"] as? Int ?? 360
                    return (h, u)
                }
                // Pick 360p–480p for crisp, smooth watchOS playback
                chosenURL = mp4s.first(where: { $0.height <= 480 })?.url ?? mp4s.first?.url
            }

            guard let streamURL = chosenURL else {
                DispatchQueue.main.async { completion(.failure(ExtractorError.streamUnavailable)) }
                return
            }

            let payload = VideoStreamPayload(
                id: "yt_\(videoID)",
                platform: .youtube,
                title: title,
                author: author,
                streamURL: streamURL,
                thumbnailURL: thumb,
                isVertical: isShort,
                durationSeconds: duration,
                startPositionSec: 0,
                autoPlay: true
            )
            DispatchQueue.main.async { completion(.success(payload)) }
        }.resume()
    }

    // MARK: - TikTok Resolver (No-Watermark Direct MP4 + Local Proxy Fallback)

    func resolveTikTok(
        urlString: String,
        relayServer: LocalVideoRelayServer,
        completion: @escaping (Result<VideoStreamPayload, Error>) -> Void
    ) {
        let encoded = urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? urlString
        guard let apiURL = URL(string: "https://www.tikwm.com/api/?url=\(encoded)") else {
            completion(.failure(ExtractorError.invalidURL))
            return
        }

        var req = URLRequest(url: apiURL)
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        session.dataTask(with: req) { data, _, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let data = data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let item = root["data"] as? [String: Any],
                  let playURL = (item["play"] as? String) ?? (item["wmplay"] as? String),
                  !playURL.isEmpty else {
                DispatchQueue.main.async { completion(.failure(ExtractorError.streamUnavailable)) }
                return
            }

            let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let authorDict = item["author"] as? [String: Any]
            let author = (authorDict?["nickname"] as? String) ?? (authorDict?["unique_id"] as? String) ?? "TikTok"
            let duration = (item["duration"] as? Double) ?? Double(item["duration"] as? Int ?? 0)
            let cover = item["cover"] as? String
            let videoID = (item["id"] as? String) ?? UUID().uuidString

            // Proxy through iPhone LAN server if available so Apple Watch avoids TikTok CDN header blocks
            let finalURL = relayServer.isRunning
                ? relayServer.proxiedStreamURL(for: playURL, referer: "https://www.tiktok.com/")
                : playURL

            let payload = VideoStreamPayload(
                id: "tt_\(videoID)",
                platform: .tiktok,
                title: (title?.isEmpty == false) ? title! : "Video TikTok",
                author: "@\(author)",
                streamURL: finalURL,
                thumbnailURL: cover,
                isVertical: true,
                durationSeconds: duration,
                startPositionSec: 0,
                autoPlay: true
            )
            DispatchQueue.main.async { completion(.success(payload)) }
        }.resume()
    }

    // MARK: - Helpers

    func extractYouTubeID(from text: String) -> String? {
        let patterns = [
            #"(?:v=|\/shorts\/|youtu\.be\/|\/embed\/)([A-Za-z0-9_-]{11})"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: text) {
                return String(text[range])
            }
        }
        return nil
    }

    private static func parseYouTubeSearchHTML(_ html: String) -> [VideoSearchItem] {
        guard let marker = html.range(of: "var ytInitialData = ") else { return [] }
        let suffix = html[marker.upperBound...]
        guard let end = suffix.range(of: ";</script>") else { return [] }
        let jsonStr = String(suffix[..<end.lowerBound])
        guard let data = jsonStr.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }

        var results: [VideoSearchItem] = []
        let contents = (((root["contents"] as? [String: Any])?["twoColumnSearchResultsRenderer"] as? [String: Any])?["primaryContents"] as? [String: Any])?["sectionListRenderer"] as? [String: Any]
        guard let sections = contents?["contents"] as? [[String: Any]] else { return [] }

        for section in sections {
            guard let itemSection = section["itemSectionRenderer"] as? [String: Any],
                  let items = itemSection["contents"] as? [[String: Any]] else { continue }
            for entry in items {
                guard let renderer = entry["videoRenderer"] as? [String: Any],
                      let vid = renderer["videoId"] as? String else { continue }
                let titleRuns = (renderer["title"] as? [String: Any])?["runs"] as? [[String: Any]]
                let title = (titleRuns?.first?["text"] as? String) ?? "YouTube"
                let ownerRuns = (renderer["ownerText"] as? [String: Any])?["runs"] as? [[String: Any]]
                let author = (ownerRuns?.first?["text"] as? String) ?? "YouTube"
                let lengthText = ((renderer["lengthText"] as? [String: Any])?["simpleText"] as? String) ?? "LIVE"

                results.append(
                    VideoSearchItem(
                        id: vid,
                        platform: .youtube,
                        title: title,
                        author: author,
                        durationText: lengthText,
                        sourceURL: "https://www.youtube.com/watch?v=\(vid)",
                        thumbnailURL: "https://i.ytimg.com/vi/\(vid)/mqdefault.jpg",
                        isVertical: false
                    )
                )
                if results.count >= 12 { return results }
            }
        }
        return results
    }

    enum ExtractorError: LocalizedError {
        case invalidURL
        case unsupportedLink
        case streamUnavailable

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Liên kết video không hợp lệ."
            case .unsupportedLink: return "Chỉ hỗ trợ link YouTube, TikTok hoặc URL video trực tiếp (.mp4/.m3u8)."
            case .streamUnavailable: return "Không tách được luồng video từ liên kết này. Hãy thử video khác."
            }
        }
    }
}
