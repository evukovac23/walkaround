import Foundation

/// Downloads named streets from OpenStreetMap through the Overpass API.
///
/// Only a bounding box is sent, never the user's exact position or
/// track. The session is ephemeral: no cookies or cache are kept.
struct OverpassClient {
    enum Failure: LocalizedError {
        case badStatus(Int)
        case notJSON

        var errorDescription: String? {
            switch self {
            case .badStatus(let code): "The street server answered with status \(code). Try again later."
            case .notJSON: "The street server is busy. Try again later."
            }
        }
    }

    /// Street types that people walk along. Motorways and trunk roads are
    /// left out, as are unnamed footpaths and service roads.
    static let highwayTypes = [
        "primary", "primary_link", "secondary", "secondary_link",
        "tertiary", "tertiary_link", "unclassified", "residential",
        "living_street", "pedestrian",
    ]

    /// Public Overpass servers, tried in order when one is busy or down.
    var endpoints = [
        URL(string: "https://overpass-api.de/api/interpreter")!,
        URL(string: "https://overpass.private.coffee/api/interpreter")!,
        URL(string: "https://overpass.kumi.systems/api/interpreter")!,
    ]
    var session = URLSession(configuration: .ephemeral)

    func fetchStreets(in box: BoundingBox) async throws -> [Street] {
        var lastError: Error = Failure.badStatus(0)
        for endpoint in endpoints {
            do {
                return try await fetchStreets(in: box, from: endpoint)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func fetchStreets(in box: BoundingBox, from endpoint: URL) async throws -> [Street] {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("Walkaround-iOS", forHTTPHeaderField: "User-Agent")
        request.httpBody = Self.formBody(query: Self.query(for: box))

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw Failure.badStatus(http.statusCode)
        }
        // Overpass reports timeouts and rate limits as HTML with status 200.
        guard data.first(where: { !$0.isWhitespace }) == UInt8(ascii: "{") else {
            throw Failure.notJSON
        }
        return try Self.parse(data)
    }

    static func query(for box: BoundingBox) -> String {
        let types = highwayTypes.joined(separator: "|")
        let bbox = [box.south, box.west, box.north, box.east]
            .map { String(format: "%.6f", $0) }
            .joined(separator: ",")
        return """
        [out:json][timeout:30];
        way["highway"~"^(\(types))$"]["name"](\(bbox));
        out tags geom;
        """
    }

    static func formBody(query: String) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return Data("data=\(encoded)".utf8)
    }

    static func parse(_ data: Data) throws -> [Street] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        return response.elements.compactMap { element in
            guard element.type == "way",
                  let name = element.tags?["name"],
                  let geometry = element.geometry, geometry.count >= 2
            else { return nil }
            return Street(
                id: element.id,
                name: name,
                kind: element.tags?["highway"] ?? "",
                points: geometry.map { Coordinate(lat: $0.lat, lon: $0.lon) }
            )
        }
    }

    private struct Response: Decodable {
        let elements: [Element]
    }

    private struct Element: Decodable {
        let type: String
        let id: Int64
        let tags: [String: String]?
        let geometry: [Point]?
    }

    private struct Point: Decodable {
        let lat: Double
        let lon: Double
    }
}

private extension UInt8 {
    var isWhitespace: Bool { self == 0x20 || self == 0x0A || self == 0x0D || self == 0x09 }
}
