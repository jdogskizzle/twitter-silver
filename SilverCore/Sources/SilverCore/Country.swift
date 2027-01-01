import Foundation

/// Where the site says an account is based.
public struct Country: Codable, Hashable, Sendable {
    /// The site's own words: a country, or a wider region such as "West Asia".
    public var name: String
    /// False when the site warns that the account may be using a VPN.
    public var isCertain: Bool

    public init(name: String, isCertain: Bool) {
        self.name = name
        self.isCertain = isCertain
    }

    /// Reads the site's "About this account" answer. `nil` inside means it names no country.
    public static func parse(_ text: String, handle: String) throws(ResponseError) -> Country? {
        guard let result = JSON(text: text)?["data"]["user_result_by_screen_name"]["result"], result.exists else {
            throw .unreadable
        }
        if let returned = result["core"]["screen_name"].string, returned.lowercased() != handle.lowercased() {
            throw .unreadable
        }
        let about = result["about_profile"]
        guard let name = about["account_based_in"].nonEmptyString else { return nil }
        return Country(name: name, isCertain: about["location_accurate"].raw as? Bool ?? true)
    }

    /// The country's flag, or a globe turned to the right side for a region.
    public var flag: String {
        let key = Self.key(name)
        if let code = Self.codes[key] {
            return String(String.UnicodeScalarView(code.unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }))
        }
        if key.contains("america") || key.contains("caribbean") { return "🌎" }
        if key.contains("asia") || key.contains("oceania") || key.contains("pacific") || key.contains("australasia") { return "🌏" }
        return "🌍"
    }

    /// The same for every spelling of a country: its code, or the name of a region.
    public var id: String { Self.codes[Self.key(name)] ?? Self.key(name) }

    /// Every country, and the regions that some accounts show in place of one.
    public static let countries: [Country] = {
        let english = Locale(identifier: "en_US")
        return NSLocale.isoCountryCodes.filter { $0.count == 2 }
            .compactMap { english.localizedString(forRegionCode: $0) }
            .map { Country(name: $0, isCertain: true) }
            .sorted { $0.name < $1.name }
    }()
    public static let regions = [
        "Africa", "Australasia", "Central Asia", "East Asia", "East Asia & Pacific", "Europe", "North Africa",
        "North America", "South America", "South Asia", "Southeast Asia", "West Asia",
    ].map { Country(name: $0, isCertain: true) }

    private static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "&", with: "and")
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespaces)
    }

    private static let codes: [String: String] = {
        var codes: [String: String] = [:]
        let english = Locale(identifier: "en_US")
        for code in NSLocale.isoCountryCodes where code.count == 2 {
            if let name = english.localizedString(forRegionCode: code) { codes[key(name)] = code }
        }
        let others = [
            "usa": "US", "united states of america": "US", "uk": "GB", "great britain": "GB",
            "korea": "KR", "south korea": "KR", "republic of korea": "KR", "north korea": "KP",
            "turkey": "TR", "turkiye": "TR", "czech republic": "CZ", "czechia": "CZ",
            "russia": "RU", "russian federation": "RU", "viet nam": "VN", "hong kong": "HK", "macau": "MO", "macao": "MO",
            "palestine": "PS", "myanmar": "MM", "burma": "MM", "ivory coast": "CI", "cote d'ivoire": "CI",
            "democratic republic of the congo": "CD", "republic of the congo": "CG", "congo": "CG",
            "iran, islamic republic of": "IR", "syrian arab republic": "SY", "taiwan": "TW",
            "moldova, republic of": "MD", "tanzania, united republic of": "TZ", "cape verde": "CV",
            "swaziland": "SZ", "macedonia": "MK", "north macedonia": "MK", "the netherlands": "NL", "kosovo": "XK",
            "bosnia and herzegovina": "BA", "trinidad and tobago": "TT", "vatican city": "VA",
        ]
        codes.merge(others) { $1 }
        return codes
    }()
}
