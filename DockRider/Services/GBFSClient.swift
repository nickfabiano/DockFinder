import Foundation

/// Fetches Citi Bike's public GBFS feeds. No API key needed.
///
/// Each feed is about 1 MB (the server doesn't compress it) and changes about once a minute, so repeat
/// checks ask for it only if it changed (ETag) and reuse the last copy when the answer is "not modified".
actor GBFSClient {
    static let stationInformationURL = URL(string: "https://gbfs.lyft.com/gbfs/2.3/bkn/en/station_information.json")!
    static let stationStatusURL = URL(string: "https://gbfs.lyft.com/gbfs/2.3/bkn/en/station_status.json")!

    /// The last copy of each feed stands in for a disk cache, so skip URLCache entirely.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private var lastCopy: [URL: (etag: String, value: Any)] = [:]
    /// Totals since launch, for tests.
    private(set) var bytesDownloaded = 0
    private(set) var notModifiedCount = 0

    struct Snapshot {
        let docks: [Dock]
        /// How long the feed says this data stays fresh.
        let ttl: TimeInterval
        let fetchedAt: Date
    }

    func stationInformation() async throws -> [StationInformation] {
        let feed: GBFSFeed<GBFSStationList<StationInformation>> = try await fetch(Self.stationInformationURL)
        return feed.data.stations
    }

    func stationStatus() async throws -> (stations: [StationStatus], ttl: TimeInterval) {
        let feed: GBFSFeed<GBFSStationList<StationStatus>> = try await fetch(Self.stationStatusURL)
        return (feed.data.stations, TimeInterval(feed.ttl ?? 60))
    }

    private func fetch<T: Decodable>(_ url: URL) async throws -> T {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        let previous = lastCopy[url]
        if let previous {
            request.setValue(previous.etag, forHTTPHeaderField: "If-None-Match")
        }
        let (data, response) = try await Self.session.data(for: request)
        bytesDownloaded += data.count
        let http = response as? HTTPURLResponse
        if http?.statusCode == 304, let value = previous?.value as? T {
            notModifiedCount += 1
            return value
        }
        if let http, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let value = try JSONDecoder().decode(T.self, from: data)
        if let etag = http?.value(forHTTPHeaderField: "ETag") {
            lastCopy[url] = (etag, value)
        }
        return value
    }
}

/// Keeps station information (names, locations — changes rarely) cached and merges it
/// with fresh station status on every poll.
@MainActor
final class DockRepository {
    private let client: GBFSClient
    private var information: [StationInformation] = []
    private var informationFetchedAt: Date?

    init(client: GBFSClient = GBFSClient()) {
        self.client = client
    }

    func snapshot() async throws -> GBFSClient.Snapshot {
        if information.isEmpty || (informationFetchedAt.map { Date().timeIntervalSince($0) > 3_600 } ?? true) {
            do {
                information = try await client.stationInformation()
                informationFetchedAt = Date()
            } catch {
                // Names and locations rarely change, so a failed hourly refresh keeps the copy we have
                // (and tries again next check) rather than losing this check's live counts.
                if information.isEmpty { throw error }
            }
        }
        let status = try await client.stationStatus()
        return GBFSClient.Snapshot(
            docks: Dock.merge(information: information, status: status.stations),
            ttl: status.ttl,
            fetchedAt: Date()
        )
    }
}
