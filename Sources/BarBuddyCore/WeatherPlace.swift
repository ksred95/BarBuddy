import Foundation

public struct WeatherPlace: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    public var region: String?
    public var district: String?
    public var countryCode: String?
    public var latitude: Double, longitude: Double
    public var population: Int?
    public var kind: String?
    public var timeZone: String?

    public init(name: String, region: String? = nil, district: String? = nil, countryCode: String? = nil, latitude: Double, longitude: Double, population: Int? = nil, kind: String? = nil, timeZone: String? = nil) {
        self.name = name; self.region = region; self.district = district; self.countryCode = countryCode
        self.latitude = latitude; self.longitude = longitude; self.population = population; self.kind = kind; self.timeZone = timeZone
    }

    /// The spot itself, to about a kilometre, so the same place is never a favourite twice.
    public var id: String { String(format: "%.2f,%.2f", latitude, longitude) }

    public var country: String? { countryCode.flatMap { Countries.name($0) } }
    /// For example "England, United Kingdom".
    public var detail: String { [region == name ? nil : region, country == name ? nil : country].compactMap { $0 }.joined(separator: ", ") }

    /// Reads Open-Meteo's list of places.
    public static func list(_ json: Data) -> [WeatherPlace]? {
        struct Reply: Decodable { var results: [Item]? }
        struct Item: Decodable { var name: String, latitude: Double, longitude: Double, admin1: String?, admin2: String?, country_code: String?, population: Int?, feature_code: String?, timezone: String? }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: json) else { return nil }
        return (reply.results ?? []).map { WeatherPlace(name: $0.name, region: $0.admin1, district: $0.admin2, countryCode: $0.country_code, latitude: $0.latitude, longitude: $0.longitude, population: $0.population, kind: $0.feature_code, timeZone: $0.timezone) }
    }

    public static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).replacingOccurrences(of: "-", with: " ")
            .filter { $0.isLetter || $0.isNumber || $0 == " " }.split(separator: " ").joined(separator: " ")
    }
}

/// One way of understanding the words typed for a place: a name, and perhaps where it is.
public struct PlaceSearch: Equatable, Sendable {
    public var name: String
    var countries: Set<String> = []
    var regions: [String] = []

    /// The one country to look in, when there is just one.
    public var country: String? { regions.isEmpty && countries.count == 1 ? countries.first : nil }
    public var isNarrowed: Bool { !countries.isEmpty || !regions.isEmpty }

    /// Every way of reading it, likeliest first. "Milton Keynes UK" is Milton Keynes in the United Kingdom, and "Paris Texas" is Paris in Texas.
    public static func ways(_ typed: String) -> [PlaceSearch] {
        let parts = typed.split(separator: ",").map { WeatherPlace.fold(String($0)) }.filter { !$0.isEmpty }
        let all = parts.joined(separator: " "), words = all.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        if let short = nicknames[all] { return [short] }
        // A whole country is shown as its capital.
        if let code = Countries.code(all), let capital = Countries.capitals[code] { return [PlaceSearch(name: capital, countries: [code]), PlaceSearch(name: all)] }
        if let capital = ["england": "London", "scotland": "Edinburgh", "wales": "Cardiff", "northern ireland": "Belfast"][all] { return [PlaceSearch(name: capital, countries: ["GB"]), PlaceSearch(name: all)] }

        var ways: [PlaceSearch] = []
        func add(_ way: PlaceSearch?) { if let way, !way.name.isEmpty, !ways.contains(way) { ways.append(way) } }
        func narrowed(_ name: String, _ tail: String) -> PlaceSearch? {
            let codes = Countries.code(tail).map { [$0] } ?? [], region = Countries.regions[tail]
            guard !codes.isEmpty || region != nil else { return nil }
            // England and Wales are regions of their country in the list of places.
            return PlaceSearch(name: nicknames[name]?.name ?? name, countries: Set(codes), regions: region.map { [$0] } ?? [])
        }
        if parts.count > 1 {
            let tail = parts.last!, head = parts[0]
            add(narrowed(head, tail)); add(PlaceSearch(name: head, regions: [tail]))
        }
        for n in stride(from: min(3, words.count - 1), to: 0, by: -1) { add(narrowed(words.dropLast(n).joined(separator: " "), words.suffix(n).joined(separator: " "))) }
        add(PlaceSearch(name: all))
        // "St Ives Cornwall", where the last words may be a county.
        for n in 1..<3 where words.count > n && words.suffix(n).joined().count > 3 { add(PlaceSearch(name: words.dropLast(n).joined(separator: " "), regions: [words.suffix(n).joined(separator: " ")])) }
        return ways
    }

    private static let nicknames: [String: PlaceSearch] = [
        "la": .init(name: "Los Angeles", countries: ["US"]), "nyc": .init(name: "New York", countries: ["US"]), "ny": .init(name: "New York", countries: ["US"]), "sf": .init(name: "San Francisco", countries: ["US"]),
        "vegas": .init(name: "Las Vegas", countries: ["US"]), "dc": .init(name: "Washington", regions: ["district of columbia"]), "washington dc": .init(name: "Washington", regions: ["district of columbia"]),
        "hague": .init(name: "The Hague"), "hk": .init(name: "Hong Kong"), "philly": .init(name: "Philadelphia", countries: ["US"]), "brum": .init(name: "Birmingham", countries: ["GB"])]

    func allows(_ p: WeatherPlace) -> Bool {
        guard isNarrowed else { return true }
        if let code = p.countryCode, countries.contains(code) { return true }
        return regions.contains { region in [p.region, p.district, p.country].contains { $0.map(WeatherPlace.fold)?.hasPrefix(region) == true } }
    }

    /// 0 for the very name, 1 for "Newcastle upon Tyne" from "Newcastle", 2 for part of a word, 3 for another name altogether.
    func closeness(_ p: WeatherPlace) -> Int {
        let wanted = WeatherPlace.fold(name), n = WeatherPlace.fold(p.name)
        return n == wanted ? 0 : n.hasPrefix(wanted + " ") ? 1 : n.hasPrefix(wanted) ? 2 : 3
    }

    /// Puts the places in order. Big ones come first, with a lean towards the user's own country, so
    /// "Bedford" is the English one here, while "Perth" is still Australia's.
    public func rank(_ found: [WeatherPlace], home: String?) -> [WeatherPlace] {
        func score(_ i: Int, _ p: WeatherPlace) -> Double {
            var s = log10(Double(max(p.population ?? 0, 10)))
            if p.countryCode == home { s += 1 }
            s -= [0, 0.3, 3, 3.5][closeness(p)]
            // The service knows other names, such as München for Munich, and puts them first.
            if i == 0, closeness(p) == 3 { s += 3 }
            let kind = p.kind ?? ""
            if !kind.hasPrefix("PPL"), !kind.hasPrefix("ADM"), !["PCLI", "ISL", "RGN", "ISLS"].contains(kind) { s -= 2 }
            return s
        }
        let order = found.enumerated().filter { allows($0.element) }.map { (score($0.offset, $0.element), $0.offset, $0.element) }.sorted { ($0.0, -$0.1) > ($1.0, -$1.1) }
        var seen: Set<String> = [], names: Set<String> = []
        return order.map(\.2).filter { p in seen.insert(p.id).inserted && names.insert("\(p.name)|\(p.detail)").inserted }
    }

    public func fits(_ p: WeatherPlace) -> Bool { closeness(p) < 3 }
    /// Whether this is surely the place meant, for words that might not be a place at all.
    public func isSurely(_ p: WeatherPlace) -> Bool { closeness(p) < 2 && (p.population ?? 0) >= 500 }
}

enum Countries {
    private static let english = Locale(identifier: "en_GB")
    static func name(_ code: String) -> String? { english.localizedString(forRegionCode: code) }

    private static let codes: [String: String] = {
        var all: [String: String] = [:]
        for region in Locale.Region.isoRegions where region.identifier.count == 2 { if let name = name(region.identifier) { all[WeatherPlace.fold(name)] = region.identifier } }
        return all.merging(["uk": "GB", "gb": "GB", "great britain": "GB", "britain": "GB", "us": "US", "usa": "US", "america": "US", "united states of america": "US", "uae": "AE", "emirates": "AE", "holland": "NL", "nz": "NZ", "ireland": "IE", "eire": "IE",
                            "czech republic": "CZ", "turkey": "TR", "ivory coast": "CI", "hong kong": "HK", "macau": "MO", "burma": "MM", "russia": "RU", "south korea": "KR", "korea": "KR",
                            "fr": "FR", "de": "DE", "es": "ES", "it": "IT", "ca": "CA", "au": "AU", "ie": "IE", "nl": "NL", "jp": "JP", "ch": "CH", "za": "ZA"]) { $1 }
    }()
    static func code(_ name: String) -> String? { codes[name] }

    /// Parts of countries, and the short forms people type after a town.
    static let regions: [String: String] = {
        var all: [String: String] = [:]
        for pair in "al alabama,ak alaska,az arizona,ar arkansas,ca california,co colorado,ct connecticut,de delaware,fl florida,ga georgia,hi hawaii,id idaho,il illinois,in indiana,ia iowa,ks kansas,ky kentucky,la louisiana,me maine,md maryland,ma massachusetts,mi michigan,mn minnesota,ms mississippi,mo missouri,mt montana,ne nebraska,nv nevada,nh new hampshire,nj new jersey,nm new mexico,ny new york,nc north carolina,nd north dakota,oh ohio,ok oklahoma,or oregon,pa pennsylvania,ri rhode island,sc south carolina,sd south dakota,tn tennessee,tx texas,ut utah,vt vermont,va virginia,wa washington,wv west virginia,wi wisconsin,wy wyoming,dc district of columbia,on ontario,qc quebec,bc british columbia,ab alberta,ns nova scotia,nsw new south wales,vic victoria,qld queensland,tas tasmania".split(separator: ",") {
            let bits = pair.split(separator: " ", maxSplits: 1).map(String.init)
            all[bits[0]] = bits[1]; all[bits[1]] = bits[1]
        }
        for name in ["england", "scotland", "wales", "northern ireland", "western australia", "south australia", "manitoba", "saskatchewan", "new brunswick"] { all[name] = name }
        return all
    }()

    /// Countries too big or well known to show the middle of. Others are found by name.
    static let capitals: [String: String] = {
        var all: [String: String] = [:]
        for pair in "GB London,US Washington,FR Paris,DE Berlin,ES Madrid,IT Rome,PT Lisbon,IE Dublin,NL Amsterdam,BE Brussels,CH Bern,AT Vienna,DK Copenhagen,SE Stockholm,NO Oslo,FI Helsinki,IS Reykjavik,PL Warsaw,CZ Prague,SK Bratislava,HU Budapest,RO Bucharest,BG Sofia,GR Athens,HR Zagreb,SI Ljubljana,RS Belgrade,BA Sarajevo,AL Tirana,MK Skopje,ME Podgorica,UA Kyiv,MD Chisinau,LT Vilnius,LV Riga,EE Tallinn,TR Ankara,CY Nicosia,MT Valletta,RU Moscow,CA Ottawa,MX Mexico City,BR Brasilia,AR Buenos Aires,CL Santiago,PE Lima,CO Bogota,EC Quito,UY Montevideo,VE Caracas,BO La Paz,PY Asuncion,CU Havana,JM Kingston,DO Santo Domingo,BB Bridgetown,BS Nassau,CR San Jose,PA Panama City,GT Guatemala City,AU Canberra,NZ Wellington,FJ Suva,JP Tokyo,CN Beijing,KR Seoul,TW Taipei,TH Bangkok,VN Hanoi,KH Phnom Penh,LA Vientiane,MM Yangon,MY Kuala Lumpur,ID Jakarta,PH Manila,IN New Delhi,PK Islamabad,BD Dhaka,LK Colombo,NP Kathmandu,MV Male,AE Abu Dhabi,SA Riyadh,QA Doha,KW Kuwait City,BH Manama,OM Muscat,JO Amman,LB Beirut,IL Jerusalem,IQ Baghdad,IR Tehran,AF Kabul,KZ Astana,UZ Tashkent,GE Tbilisi,AM Yerevan,AZ Baku,EG Cairo,MA Rabat,TN Tunis,DZ Algiers,LY Tripoli,SD Khartoum,ET Addis Ababa,KE Nairobi,TZ Dodoma,UG Kampala,RW Kigali,GH Accra,NG Abuja,SN Dakar,GM Banjul,CM Yaounde,ZA Cape Town,NA Windhoek,BW Gaborone,ZW Harare,ZM Lusaka,MZ Maputo,MG Antananarivo,MU Port Louis".split(separator: ",") {
            all[String(pair.prefix(2))] = String(pair.dropFirst(3))
        }
        return all
    }()
}
