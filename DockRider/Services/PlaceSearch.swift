import MapKit
import Observation

/// Type-ahead destination search, biased to New York City.
@MainActor
@Observable
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var query = ""
    private(set) var results: [MKLocalSearchCompletion] = []

    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    static let nycRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 40.73, longitude: -73.97),
        span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.35)
    )

    override init() {
        super.init()
        completer.delegate = self
        completer.region = Self.nycRegion
        completer.resultTypes = [.address, .pointOfInterest]
        if #available(iOS 18.0, *) {
            // Only suggest places in the city. On iOS 17 the region is just a hint; a place
            // elsewhere then shows as having no docks nearby.
            completer.regionPriority = .required
        }
    }

    func update(query text: String) {
        query = text
        completer.queryFragment = text
        if text.isEmpty { results = [] }
    }

    func resolve(_ completion: MKLocalSearchCompletion) async -> Destination? {
        let request = MKLocalSearch.Request(completion: completion)
        request.region = Self.nycRegion
        if #available(iOS 18.0, *) {
            request.regionPriority = .required
        }
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        let coordinate = item.placemark.coordinate
        return Destination(name: completion.title,
                           coordinate: Coordinate(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let latest = completer.results
        Task { @MainActor in self.results = latest }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.results = [] }
    }
}
