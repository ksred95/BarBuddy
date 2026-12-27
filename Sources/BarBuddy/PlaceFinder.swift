import Contacts
import CoreLocation
import MapKit
import Observation

struct Place: Equatable {
    var title: String
    var address = ""
    var latitude: Double?
    var longitude: Double?

    var location: CLLocation? {
        guard let latitude, let longitude else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }
    /// Apple Calendar shows the first line as the name and the rest as the address.
    var calendarText: String { address.isEmpty || address == title ? title : title + "\n" + address }
}

struct PlaceSuggestion: Identifiable, Equatable {
    enum Source: Equatable { case contact, online(MKLocalSearchCompletion), nearby(Double, Double), askForContacts, askForLocation }
    var id: String
    var title: String
    var subtitle: String
    var symbol: String
    var source: Source
    var distance: String?
}

/// Suggests places from Contacts (offline) and Apple Maps (online). Only the
/// words typed as a place, and roughly where to look, are ever sent to Apple.
@MainActor @Observable
final class PlaceFinder: NSObject, MKLocalSearchCompleterDelegate {
    private var fromContacts: [PlaceSuggestion] = []
    private var fromMaps: [PlaceSuggestion] = []
    /// Places around the user, nearest first.
    private var nearby: [PlaceSuggestion] = []
    private(set) var contactsStatus = CNContactStore.authorizationStatus(for: .contacts)
    @ObservationIgnored private var query = ""
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Made for the first search, as Maps takes a fair bit of memory.
    @ObservationIgnored private lazy var completer = {
        let made = MKLocalSearchCompleter()
        made.delegate = self
        made.resultTypes = [.address, .pointOfInterest]
        return made
    }()

    var suggestions: [PlaceSuggestion] {
        guard query.count > 1 else { return [] }
        var all = Array(fromContacts.prefix(3))
        // Nearby places with a matching name, then Apple's own suggestions, then anything else close by.
        let matching = nearby.filter { Self.plain($0.title).contains(Self.plain(query)) }
        for place in matching + fromMaps + nearby where all.count < 5 {
            if !all.contains(where: { $0.id == place.id || Self.isSame($0, place) }) { all.append(place) }
        }
        if Preferences.shared.searchesMaps, Whereabouts.shared.status == .notDetermined {
            all = Array(all.prefix(4)) + [.init(id: "near", title: "Show places near me first…", subtitle: "", symbol: "location.circle.fill", source: .askForLocation)]
        } else if contactsStatus == .notDetermined {
            all = Array(all.prefix(4)) + [.init(id: "ask", title: "Include addresses from Contacts…", subtitle: "", symbol: "person.crop.circle.badge.plus", source: .askForContacts)]
        }
        return all
    }

    /// "McDonald's" and "mcdonalds" should match.
    private static func plain(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    private static func isSame(_ a: PlaceSuggestion, _ b: PlaceSuggestion) -> Bool {
        guard plain(a.title) == plain(b.title) else { return false }
        // Apple writes the same address in different ways, so compare postcodes.
        func postcode(_ s: String) -> Substring? { s.firstMatch(of: #/[A-Z]{1,2}\d[A-Z\d]? ?\d[A-Z]{2}/#)?.output }
        if let x = postcode(a.subtitle), let y = postcode(b.subtitle) { return x == y }
        return plain(a.subtitle) == plain(b.subtitle)
    }

    private func searchNearby(_ text: String) async -> [PlaceSuggestion] {
        guard let here = Whereabouts.shared.location else { return [] }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
        request.regionPriority = .required
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return [] }
        return items.map { ($0, $0.location.distance(from: here)) }.filter { $0.1 < 40_000 }.sorted { $0.1 < $1.1 }.prefix(5).map { item, metres in
            let spot = item.location.coordinate
            let address = (item.address?.fullAddress ?? "").split(separator: "\n").joined(separator: ", ")
            return PlaceSuggestion(id: "near\(spot.latitude),\(spot.longitude)", title: item.name ?? text, subtitle: address,
                                   symbol: "mappin.circle.fill", source: .nearby(spot.latitude, spot.longitude),
                                   distance: Measurement(value: metres, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)))
        }
    }

    func search(_ text: String?) {
        let text = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != query else { return }
        query = text
        task?.cancel(); completer.cancel()
        guard text.count > 1 else { fromContacts = []; fromMaps = []; nearby = []; return }
        let useContacts = contactsStatus == .authorized
        if Preferences.shared.searchesMaps {
            Whereabouts.shared.onChange = { [weak self] in self?.searchAgain() }
            Whereabouts.shared.refresh()
        }
        task = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let usesMaps = Preferences.shared.searchesMaps
            if usesMaps {
                if let here = Whereabouts.shared.location {
                    completer.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
                }
                completer.queryFragment = text
            } else { fromMaps = [] }
            let hits = useContacts ? await Self.contacts(matching: text) : []
            guard !Task.isCancelled else { return }
            fromContacts = hits
            let close = usesMaps ? await searchNearby(text) : []
            guard !Task.isCancelled else { return }
            nearby = close
        }
    }

    func requestContacts() async {
        _ = try? await CNContactStore().requestAccess(for: .contacts)
        refreshStatus()
        searchAgain()
    }

    private func searchAgain() {
        let again = query
        query = ""
        search(again)
    }

    func refreshStatus() { contactsStatus = CNContactStore.authorizationStatus(for: .contacts) }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            guard completer.queryFragment == query else { return }
            fromMaps = completer.results.enumerated().map {
                .init(id: "map\($0.offset)-\($0.element.title)-\($0.element.subtitle)", title: $0.element.title, subtitle: $0.element.subtitle,
                      symbol: "mappin.circle.fill", source: .online($0.element))
            }
        }
    }

    /// Usually means there is no connection, so only Contacts can help.
    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { fromMaps = [] }
    }

    func resolve(_ s: PlaceSuggestion) async -> Place {
        switch s.source {
        case .online(let completion):
            let found = try? await MKLocalSearch(request: .init(completion: completion)).start().mapItems.first
            let spot = found?.location.coordinate
            return Place(title: s.title, address: s.subtitle, latitude: spot?.latitude, longitude: spot?.longitude)
        case .contact:
            var place = Place(title: s.title, address: s.subtitle)
            if Preferences.shared.searchesMaps, let found = try? await MKGeocodingRequest(addressString: s.subtitle)?.mapItems.first {
                place.latitude = found.location.coordinate.latitude
                place.longitude = found.location.coordinate.longitude
            }
            return place
        case .nearby(let latitude, let longitude):
            return Place(title: s.title, address: s.subtitle, latitude: latitude, longitude: longitude)
        case .askForContacts, .askForLocation: return Place(title: query)
        }
    }

    private nonisolated static func contacts(matching text: String) async -> [PlaceSuggestion] {
        await Task.detached {
            let store = CNContactStore()
            let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName), CNContactOrganizationNameKey as CNKeyDescriptor,
                        CNContactPostalAddressesKey as CNKeyDescriptor]
            func rows(_ contact: CNContact, mine: Bool) -> [PlaceSuggestion] {
                contact.postalAddresses.compactMap { entry in
                    let label = CNLabeledValue<CNPostalAddress>.localizedString(forLabel: entry.label ?? "").capitalized
                    if mine, !label.lowercased().hasPrefix(text.lowercased()) { return nil }
                    let name = CNContactFormatter.string(from: contact, style: .fullName) ?? contact.organizationName
                    let address = CNPostalAddressFormatter.string(from: entry.value, style: .mailingAddress)
                        .split(separator: "\n").joined(separator: ", ")
                    guard !address.isEmpty else { return nil }
                    return .init(id: contact.identifier + entry.identifier, title: mine || label.isEmpty ? (mine ? label : name) : "\(name) (\(label))",
                                 subtitle: address, symbol: label.lowercased() == "work" ? "briefcase.circle.fill" : mine ? "house.circle.fill" : "person.crop.circle.fill",
                                 source: .contact)
                }
            }
            let me = (try? store.unifiedMeContactWithKeys(toFetch: keys)).map { rows($0, mine: true) } ?? []
            let others = (try? store.unifiedContacts(matching: CNContact.predicateForContacts(matchingName: text), keysToFetch: keys)) ?? []
            return me + others.flatMap { rows($0, mine: false) }
        }.value
    }
}
