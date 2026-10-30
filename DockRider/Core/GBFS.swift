import Foundation

/// Models for Citi Bike's public GBFS 2.3 feed.
/// https://gbfs.citibikenyc.com/gbfs/2.3/gbfs.json
///
/// Citi Bike publishes booleans such as `is_returning` as 0/1 integers even though the
/// spec says booleans, so every field here is decoded leniently.

struct GBFSFeed<Payload: Decodable>: Decodable {
    let lastUpdated: Double?
    let ttl: Int?
    let data: Payload

    enum CodingKeys: String, CodingKey {
        case lastUpdated = "last_updated"
        case ttl
        case data
    }
}

struct GBFSStationList<Station: Decodable>: Decodable {
    let stations: [Station]
}

struct StationInformation: Decodable, Equatable {
    let stationId: String
    let name: String
    let lat: Double
    let lon: Double
    let capacity: Int?

    enum CodingKeys: String, CodingKey {
        case stationId = "station_id"
        case name, lat, lon, capacity
    }

    init(stationId: String, name: String, lat: Double, lon: Double, capacity: Int?) {
        self.stationId = stationId
        self.name = name
        self.lat = lat
        self.lon = lon
        self.capacity = capacity
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stationId = try c.decodeFlexibleString(forKey: .stationId)
        name = try c.decode(String.self, forKey: .name)
        lat = try c.decodeFlexibleDouble(forKey: .lat)
        lon = try c.decodeFlexibleDouble(forKey: .lon)
        capacity = try c.decodeFlexibleIntIfPresent(forKey: .capacity)
    }
}

struct StationStatus: Decodable, Equatable {
    let stationId: String
    let numBikesAvailable: Int
    /// E-bikes ready to rent, counted in `numBikesAvailable` too. Not every feed has it.
    let numEbikesAvailable: Int?
    let numDocksAvailable: Int
    /// Docks Citi Bike knows are broken. Not every feed has it.
    let numDocksDisabled: Int?
    let isInstalled: Bool
    let isRenting: Bool
    let isReturning: Bool
    let lastReported: Date?

    enum CodingKeys: String, CodingKey {
        case stationId = "station_id"
        case numBikesAvailable = "num_bikes_available"
        case numEbikesAvailable = "num_ebikes_available"
        case numDocksAvailable = "num_docks_available"
        case numDocksDisabled = "num_docks_disabled"
        case isInstalled = "is_installed"
        case isRenting = "is_renting"
        case isReturning = "is_returning"
        case lastReported = "last_reported"
    }

    init(stationId: String, numBikesAvailable: Int, numEbikesAvailable: Int? = nil, numDocksAvailable: Int, numDocksDisabled: Int? = nil,
         isInstalled: Bool = true, isRenting: Bool = true, isReturning: Bool = true,
         lastReported: Date? = nil) {
        self.stationId = stationId
        self.numBikesAvailable = numBikesAvailable
        self.numEbikesAvailable = numEbikesAvailable
        self.numDocksAvailable = numDocksAvailable
        self.numDocksDisabled = numDocksDisabled
        self.isInstalled = isInstalled
        self.isRenting = isRenting
        self.isReturning = isReturning
        self.lastReported = lastReported
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stationId = try c.decodeFlexibleString(forKey: .stationId)
        numBikesAvailable = try c.decodeFlexibleIntIfPresent(forKey: .numBikesAvailable) ?? 0
        numEbikesAvailable = try c.decodeFlexibleIntIfPresent(forKey: .numEbikesAvailable)
        numDocksAvailable = try c.decodeFlexibleIntIfPresent(forKey: .numDocksAvailable) ?? 0
        numDocksDisabled = try c.decodeFlexibleIntIfPresent(forKey: .numDocksDisabled)
        isInstalled = try c.decodeFlexibleBoolIfPresent(forKey: .isInstalled) ?? true
        isRenting = try c.decodeFlexibleBoolIfPresent(forKey: .isRenting) ?? true
        isReturning = try c.decodeFlexibleBoolIfPresent(forKey: .isReturning) ?? true
        if let seconds = try c.decodeFlexibleDoubleIfPresent(forKey: .lastReported) {
            lastReported = Date(timeIntervalSince1970: seconds)
        } else {
            lastReported = nil
        }
    }
}

// MARK: - Lenient decoding helpers

extension KeyedDecodingContainer {
    func decodeFlexibleString(forKey key: Key) throws -> String {
        if let s = try? decode(String.self, forKey: key) { return s }
        if let i = try? decode(Int.self, forKey: key) { return String(i) }
        return try decode(String.self, forKey: key) // rethrows the original error
    }

    func decodeFlexibleDouble(forKey key: Key) throws -> Double {
        if let value = try decodeFlexibleDoubleIfPresent(forKey: key) { return value }
        throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "Missing \(key.stringValue)"))
    }

    func decodeFlexibleDoubleIfPresent(forKey key: Key) throws -> Double? {
        guard contains(key), (try? decodeNil(forKey: key)) == false else { return nil }
        if let d = try? decode(Double.self, forKey: key) { return d }
        if let s = try? decode(String.self, forKey: key), let d = Double(s) { return d }
        return nil
    }

    func decodeFlexibleIntIfPresent(forKey key: Key) throws -> Int? {
        guard contains(key), (try? decodeNil(forKey: key)) == false else { return nil }
        if let i = try? decode(Int.self, forKey: key) { return i }
        if let d = try? decode(Double.self, forKey: key) { return Int(d) }
        if let s = try? decode(String.self, forKey: key), let i = Int(s) { return i }
        return nil
    }

    func decodeFlexibleBoolIfPresent(forKey key: Key) throws -> Bool? {
        guard contains(key), (try? decodeNil(forKey: key)) == false else { return nil }
        if let b = try? decode(Bool.self, forKey: key) { return b }
        if let i = try? decode(Int.self, forKey: key) { return i != 0 }
        if let s = try? decode(String.self, forKey: key) {
            return ["1", "true", "yes"].contains(s.lowercased())
        }
        return nil
    }
}
