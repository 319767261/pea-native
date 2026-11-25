import CoreLocation
import Foundation

/// A geographic datum the app can name in the UI.
///
/// The app's own storage stays in one frame (`LocationTarget`), so this type only
/// exists at the edges: reading a coordinate out of pasted text, and converting one
/// before it is handed to another product's world view.
enum CoordinateDatum: String, CaseIterable, Identifiable, Sendable {
    /// Raw GPS and everything outside mainland China.
    case wgs84
    /// 国测局 offset frame used by AutoNavi, Tencent and Apple Maps inside China.
    case gcj02
    /// Baidu's additional offset layered on top of GCJ-02.
    case bd09

    var id: String { rawValue }
}

/// One coordinate read out of free-form text.
struct ParsedCoordinate: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
    /// Leading label from a batch line, when the line carried one.
    var name: String?
    /// True when the pair only made sense after swapping, e.g. `121.47,31.23`.
    var swapped: Bool = false
    /// Datum implied by the text itself (a pasted share link), when recognisable.
    var suggestedDatum: CoordinateDatum?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum CoordinateInterpretation: Equatable, Sendable {
    case coordinate(ParsedCoordinate)
    /// Shaped like a coordinate but outside the legal range.
    case invalid
    /// Ordinary search text; the caller should fall through to place lookup.
    case notCoordinates
}

/// Reading, converting and measuring coordinates.
///
/// Distance uses the haversine formula rather than `CLLocation` so the maths is
/// testable without a location stack and never depends on the runtime's cached
/// earth model. Agreement with `CLLocation.distance` is within 0.5 %, which is far
/// below the resolution the UI shows.
enum CoordinateToolkit {
    private static let earthRadius = 6_371_008.8

    // MARK: - Datum conversion

    static func convert(
        _ coordinate: CLLocationCoordinate2D,
        from source: CoordinateDatum,
        to target: CoordinateDatum
    ) -> CLLocationCoordinate2D {
        guard source != target else { return coordinate }
        return fromWGS84(toWGS84(coordinate, from: source), to: target)
    }

    static func convert(
        latitude: Double,
        longitude: Double,
        from source: CoordinateDatum,
        to target: CoordinateDatum
    ) -> ParsedCoordinate {
        let point = convert(
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            from: source,
            to: target
        )
        return ParsedCoordinate(latitude: point.latitude, longitude: point.longitude)
    }

    private static func toWGS84(
        _ coordinate: CLLocationCoordinate2D,
        from datum: CoordinateDatum
    ) -> CLLocationCoordinate2D {
        switch datum {
        case .wgs84:
            return coordinate
        case .gcj02:
            return ChinaCoordinateTransform.gcj02ToWGS84(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
        case .bd09:
            let gcj = bd09ToGCJ02(coordinate)
            return ChinaCoordinateTransform.gcj02ToWGS84(
                latitude: gcj.latitude,
                longitude: gcj.longitude
            )
        }
    }

    private static func fromWGS84(
        _ coordinate: CLLocationCoordinate2D,
        to datum: CoordinateDatum
    ) -> CLLocationCoordinate2D {
        switch datum {
        case .wgs84:
            return coordinate
        case .gcj02:
            return ChinaCoordinateTransform.wgs84ToGCJ02(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
        case .bd09:
            let gcj = ChinaCoordinateTransform.wgs84ToGCJ02(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
            return gcj02ToBD09(gcj)
        }
    }

    /// Baidu's extra offset. The `3000/180` factor is the constant Baidu publishes
    /// for this transform; there is no closed form inverse, so the reverse only
    /// undoes the arithmetic that was applied.
    private static func gcj02ToBD09(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let xPi = Double.pi * 3000.0 / 180.0
        let latitude = coordinate.latitude
        let longitude = coordinate.longitude
        let z = sqrt(longitude * longitude + latitude * latitude) + 0.00002 * sin(latitude * xPi)
        let theta = atan2(latitude, longitude) + 0.000003 * cos(longitude * xPi)
        return CLLocationCoordinate2D(
            latitude: z * sin(theta) + 0.006,
            longitude: z * cos(theta) + 0.0065
        )
    }

    private static func bd09ToGCJ02(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let xPi = Double.pi * 3000.0 / 180.0
        let x = coordinate.longitude - 0.0065
        let y = coordinate.latitude - 0.006
        let z = sqrt(x * x + y * y) - 0.00002 * sin(y * xPi)
        let theta = atan2(y, x) - 0.000003 * cos(x * xPi)
        return CLLocationCoordinate2D(
            latitude: z * sin(theta),
            longitude: z * cos(theta)
        )
    }

    // MARK: - Measurement

    static func distance(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> Double {
        let startLatitude = start.latitude * .pi / 180
        let endLatitude = end.latitude * .pi / 180
        let latitudeDelta = endLatitude - startLatitude
        let longitudeDelta = (end.longitude - start.longitude) * .pi / 180

        let haversine = sin(latitudeDelta / 2) * sin(latitudeDelta / 2)
            + cos(startLatitude) * cos(endLatitude)
            * sin(longitudeDelta / 2) * sin(longitudeDelta / 2)
        // Floating point can push the sum a hair past 1, which makes sqrt(1 - a) NaN.
        let clamped = min(1, max(0, haversine))
        return 2 * earthRadius * atan2(sqrt(clamped), sqrt(1 - clamped))
    }

    /// Initial bearing in degrees clockwise from north, `0..<360`.
    static func bearing(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> Double {
        let startLatitude = start.latitude * .pi / 180
        let endLatitude = end.latitude * .pi / 180
        let longitudeDelta = (end.longitude - start.longitude) * .pi / 180

        let y = sin(longitudeDelta) * cos(endLatitude)
        let x = cos(startLatitude) * sin(endLatitude)
            - sin(startLatitude) * cos(endLatitude) * cos(longitudeDelta)
        let degrees = atan2(y, x) * 180 / .pi
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    // MARK: - Formatting

    static func decimalString(_ latitude: Double, _ longitude: Double, digits: Int = 6) -> String {
        String(format: "%.\(digits)f, %.\(digits)f", latitude, longitude)
    }

    static func decimalString(_ coordinate: CLLocationCoordinate2D, digits: Int = 6) -> String {
        decimalString(coordinate.latitude, coordinate.longitude, digits: digits)
    }

    static func degreesMinutesSeconds(_ value: Double, isLatitude: Bool) -> String {
        let hemisphere: String
        if isLatitude {
            hemisphere = value < 0 ? "S" : "N"
        } else {
            hemisphere = value < 0 ? "W" : "E"
        }

        let total = abs(value)
        var degrees = floor(total)
        let minuteTotal = (total - degrees) * 60
        var minutes = floor(minuteTotal)
        var seconds = (minuteTotal - minutes) * 60

        // A value a hair under the next whole minute should read as that minute
        // rather than as 59.99".
        if seconds >= 59.95 {
            seconds = 0
            minutes += 1
        }
        if minutes >= 60 {
            minutes -= 60
            degrees += 1
        }

        return String(
            format: "%.0f°%.0f'%.1f\" %@",
            degrees,
            minutes,
            seconds,
            hemisphere
        )
    }

    /// Both halves of a DMS pair, e.g. `31°13'49.4" N, 121°28'25.3" E`.
    static func degreesMinutesSeconds(_ coordinate: CLLocationCoordinate2D) -> String {
        "\(degreesMinutesSeconds(coordinate.latitude, isLatitude: true)), "
            + degreesMinutesSeconds(coordinate.longitude, isLatitude: false)
    }

    /// A distance a person can read at a glance, switching units at 1 km.
    static func distanceText(_ meters: Double) -> String {
        guard meters.isFinite else { return "—" }
        if meters < 1_000 {
            return String(format: "%.0f m", meters)
        }
        if meters < 10_000 {
            return String(format: "%.2f km", meters / 1_000)
        }
        return String(format: "%.1f km", meters / 1_000)
    }

    // MARK: - Parsing

    /// Everything a pasted blob might contain, one entry per recognisable line.
    static func parse(_ text: String) -> [ParsedCoordinate] {
        if let link = parseShareLink(text) { return [link] }

        return text
            .split(whereSeparator: \.isNewline)
            .compactMap { parseLine(String($0)) }
    }

    /// Text a search field may turn into a map point.
    ///
    /// Keeps the pre-existing behaviour of treating a bare pair as the map's own
    /// frame; the datum picker only exists in the tools screen because a search
    /// field has no room to ask.
    static func interpret(_ text: String) -> CoordinateInterpretation {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .notCoordinates }

        // A link without a scheme (`uri.amap.com/...`) is still a link; the host
        // check inside `parseShareLink` is what decides.
        if let link = parseShareLink(trimmed) {
            return .coordinate(link)
        }
        if let single = parseLine(trimmed) {
            return .coordinate(single)
        }
        // A bare integer pair is a coordinate in a search field but a room number in a
        // pasted list, so `parseLine` rejects it and only the search path opts back in.
        if let plain = plainCommaPair(trimmed) {
            return .coordinate(plain)
        }
        if resemblesCoordinate(trimmed) {
            return .invalid
        }
        return .notCoordinates
    }

    /// `1,2` — legal input for a search field even without a decimal point.
    private static func plainCommaPair(_ text: String) -> ParsedCoordinate? {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let latitudeText = parts[0].trimmingCharacters(in: .whitespaces)
        let longitudeText = parts[1].trimmingCharacters(in: .whitespaces)
        guard
            let latitude = Double(latitudeText),
            let longitude = Double(longitudeText),
            (-90.0...90.0).contains(latitude),
            (-180.0...180.0).contains(longitude)
        else { return nil }
        return ParsedCoordinate(latitude: latitude, longitude: longitude)
    }

    /// One line: optional label, then a coordinate pair in any of the shapes people
    /// actually paste — decimal, signed, hemisphere-suffixed, or degrees/minutes/seconds.
    static func parseLine(_ line: String) -> ParsedCoordinate? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let dms = parseDMS(trimmed) { return dms }
        return parseDecimal(trimmed)
    }

    // MARK: Degree / minute / second

    private static let dmsPattern = try! NSRegularExpression(
        pattern: #"(\d{1,3}(?:\.\d+)?)\s*[°º度]\s*(?:(\d{1,2}(?:\.\d+)?)\s*[分'′])?\s*(?:(\d{1,2}(?:\.\d+)?)\s*[秒"″])?\s*([NSEWnsew北南东西])?"#,
        options: []
    )

    private static func parseDMS(_ text: String) -> ParsedCoordinate? {
        guard text.contains("°") || text.contains("度") || text.contains("º") else { return nil }

        let range = NSRange(text.startIndex..., in: text)
        let matches = dmsPattern.matches(in: text, range: range)
        guard matches.count >= 1 else { return nil }

        var latitude: Double?
        var longitude: Double?
        var bare: [Double] = []
        var firstStart = text.endIndex
        var lastEnd = text.startIndex
        var covered = 0

        for match in matches {
            guard
                let valueRange = Range(match.range(at: 1), in: text),
                let degrees = Double(text[valueRange])
            else { continue }

            let minuteText = component(match, at: 2, in: text) ?? ""
            let secondText = component(match, at: 3, in: text) ?? ""
            let direction = component(match, at: 4, in: text)

            let minutePart: Double = (Double(minuteText) ?? 0) / 60
            let secondPart: Double = (Double(secondText) ?? 0) / 3_600
            var value: Double = degrees + minutePart + secondPart
            switch direction {
            case "S", "s", "W", "w", "南", "西":
                value = -value
            default:
                break
            }

            let tokenRange = match.range.location == NSNotFound ? valueRange : Range(match.range, in: text) ?? valueRange
            firstStart = min(firstStart, tokenRange.lowerBound)
            lastEnd = max(lastEnd, tokenRange.upperBound)
            covered += 1

            switch direction {
            case "N", "n", "S", "s", "北", "南":
                if latitude == nil { latitude = value } else { bare.append(value) }
            case "E", "e", "W", "w", "东", "西":
                if longitude == nil { longitude = value } else { bare.append(value) }
            default:
                bare.append(value)
            }
        }

        guard covered >= 2 || (latitude != nil && longitude != nil) else { return nil }

        var consumed = 0
        for value in bare where consumed < 2 {
            if latitude == nil {
                latitude = value
                consumed += 1
            } else if longitude == nil {
                longitude = value
                consumed += 1
            } else {
                break
            }
        }

        guard var resolvedLatitude = latitude, var resolvedLongitude = longitude else { return nil }

        var swapped = false
        if abs(resolvedLatitude) > 90, abs(resolvedLongitude) <= 90 {
            swap(&resolvedLatitude, &resolvedLongitude)
            swapped = true
        }
        guard abs(resolvedLatitude) <= 90, abs(resolvedLongitude) <= 180 else { return nil }

        let name = label(before: firstStart, in: text)
        return ParsedCoordinate(
            latitude: resolvedLatitude,
            longitude: resolvedLongitude,
            name: name,
            swapped: swapped,
            suggestedDatum: nil
        )
    }

    private static func component(_ match: NSTextCheckingResult, at index: Int, in text: String) -> String? {
        guard index < match.numberOfRanges, let range = Range(match.range(at: index), in: text) else {
            return nil
        }
        let value = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    // MARK: Decimal

    private static let decimalPattern = try! NSRegularExpression(
        pattern: #"([NSEWnsew])?\s*([-+]?\d{1,3}(?:\.\d{1,12})?)\s*([NSEWnsew])?"#,
        options: []
    )

    private static func parseDecimal(_ text: String) -> ParsedCoordinate? {
        let range = NSRange(text.startIndex..., in: text)
        let matches = decimalPattern.matches(in: text, range: range)
        guard !matches.isEmpty else { return nil }

        var latitude: Double?
        var longitude: Double?
        var bare: [(value: Double, start: String.Index, end: String.Index)] = []
        var firstStart = text.endIndex
        var lastEnd = text.startIndex

        for match in matches {
            guard
                let valueRange = Range(match.range(at: 2), in: text),
                let value = Double(text[valueRange])
            else { continue }

            let prefix = component(match, at: 1, in: text)
            let suffix = component(match, at: 3, in: text)
            let direction = prefix ?? suffix

            let tokenEnd = Range(match.range, in: text)?.upperBound ?? valueRange.upperBound
            let tokenStart = Range(match.range, in: text)?.lowerBound ?? valueRange.lowerBound

            switch direction {
            case "N", "n", "S", "s":
                let signed = (direction == "S" || direction == "s") ? -value : value
                if latitude == nil { latitude = signed } else { bare.append((signed, tokenStart, tokenEnd)) }
            case "E", "e", "W", "w":
                let signed = (direction == "W" || direction == "w") ? -value : value
                if longitude == nil { longitude = signed } else { bare.append((signed, tokenStart, tokenEnd)) }
            default:
                bare.append((value, tokenStart, tokenEnd))
            }

            firstStart = min(firstStart, tokenStart)
            lastEnd = max(lastEnd, tokenEnd)
        }

        // Fill whatever the hemisphere letters did not pin down, oldest first.
        var cursor = 0
        while cursor < bare.count, latitude == nil || longitude == nil {
            let token = bare[cursor]
            if latitude == nil {
                latitude = token.value
            } else if longitude == nil {
                longitude = token.value
            }
            cursor += 1
        }

        guard var resolvedLatitude = latitude, var resolvedLongitude = longitude else { return nil }

        // `121.47,31.23` is what AutoNavi and Tencent hand you; `31.23,121.47` is what
        // Google and Apple hand you. Only the out-of-range half is unambiguous.
        var swapped = false
        if abs(resolvedLatitude) > 90, abs(resolvedLongitude) <= 90 {
            swap(&resolvedLatitude, &resolvedLongitude)
            swapped = true
        }
        guard abs(resolvedLatitude) <= 90, abs(resolvedLongitude) <= 180 else { return nil }

        // A bare integer pair is far more likely a place name with numbers in it
        // ("Line 2, 3号口") than a coordinate, so require a decimal point for those.
        if !swapped, !text.contains("."), abs(resolvedLatitude) <= 90 {
            return nil
        }

        return ParsedCoordinate(
            latitude: resolvedLatitude,
            longitude: resolvedLongitude,
            name: label(before: firstStart, in: text),
            swapped: swapped,
            suggestedDatum: nil
        )
    }

    private static func label(before index: String.Index, in text: String) -> String? {
        guard index > text.startIndex else { return nil }
        let prefix = text[text.startIndex..<index]
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;，；、\t|").union(.whitespacesAndNewlines))
        return prefix.isEmpty ? nil : prefix
    }

    // MARK: Share links

    /// `amap.com/...?q=31.2,121.4`, `maps.apple.com/?ll=`, `google.com/maps/@lat,lon,15z`,
    /// `geo:31.2,121.4`. Short links (`surl.amap.com/xxxx`) carry no coordinate and
    /// cannot be resolved without a network round trip, so they fall through.
    private static let linkPatterns: [(pattern: String, datum: CoordinateDatum?)] = [
        (#"(?:[?&](?:lat|latitude)=)(-?\d{1,3}(?:\.\d+)?)[^0-9-]+(?:[?&](?:lon|lng|longitude)=)(-?\d{1,3}(?:\.\d+)?)"#, nil),
        (#"(?:[?&](?:q|ll|sll|latlng|center|location|position|coordinate|pt)=)(-?\d{1,3}(?:\.\d+)?),(-?\d{1,3}(?:\.\d+)?)"#, nil),
        (#"/@(-?\d{1,3}(?:\.\d+)?),(-?\d{1,3}(?:\.\d+)?)"#, .wgs84),
        (#"^geo:(-?\d{1,3}(?:\.\d+)?),(-?\d{1,3}(?:\.\d+)?)"#, .wgs84)
    ]

    private static let compiledLinkPatterns: [(regex: NSRegularExpression, datum: CoordinateDatum?)] =
        linkPatterns.compactMap { entry in
            guard let regex = try? NSRegularExpression(pattern: entry.pattern, options: [.caseInsensitive]) else {
                return nil
            }
            return (regex, entry.datum)
        }

    /// Pulled out separately so the tools screen can explain "this is a share link"
    /// even when the user pastes one into the single-coordinate field.
    static func parseShareLink(_ text: String) -> ParsedCoordinate? {
        let lowered = text.lowercased()
        let looksLikeLink = lowered.contains("http")
            || lowered.hasPrefix("geo:")
            || lowered.contains("amap.com")
            || lowered.contains("gaode.com")
            || lowered.contains("map.baidu")
            || lowered.contains("map.qq.com")
            || lowered.contains("maps.apple")
            || lowered.contains("google.com/maps")
        guard looksLikeLink else { return nil }

        for entry in compiledLinkPatterns {
            let range = NSRange(text.startIndex..., in: text)
            guard let match = entry.regex.firstMatch(in: text, range: range) else { continue }
            guard
                let latitudeRange = Range(match.range(at: 1), in: text),
                let longitudeRange = Range(match.range(at: 2), in: text),
                let latitude = Double(text[latitudeRange]),
                let longitude = Double(text[longitudeRange])
            else { continue }

            var resolvedLatitude = latitude
            var resolvedLongitude = longitude
            var swapped = false
            if abs(resolvedLatitude) > 90, abs(resolvedLongitude) <= 90 {
                swap(&resolvedLatitude, &resolvedLongitude)
                swapped = true
            }
            guard abs(resolvedLatitude) <= 90, abs(resolvedLongitude) <= 180 else { continue }

            return ParsedCoordinate(
                latitude: resolvedLatitude,
                longitude: resolvedLongitude,
                name: nil,
                swapped: swapped,
                suggestedDatum: entry.datum ?? datum(forHost: lowered)
            )
        }
        return nil
    }

    /// A link's host is the only honest hint about which datum its numbers live in.
    private static func datum(forHost url: String) -> CoordinateDatum? {
        if url.contains("map.baidu.") { return .bd09 }
        if url.contains("amap.com")
            || url.contains("gaode.com")
            || url.contains("map.qq.com")
            || url.contains("maps.qq.com")
            || url.contains("weixin.qq.com") {
            return .gcj02
        }
        if url.contains("maps.apple") || url.contains("google.com/maps") || url.contains("bing.com/maps") {
            return .wgs84
        }
        return nil
    }

    private static func resemblesCoordinate(_ text: String) -> Bool {
        guard text.contains(",") || text.contains("°") || text.contains("度") else { return false }
        guard text.count <= 80 else { return false }

        let range = NSRange(text.startIndex..., in: text)
        let values = decimalPattern.matches(in: text, range: range).compactMap { match -> Double? in
            guard let valueRange = Range(match.range(at: 2), in: text) else { return nil }
            return Double(text[valueRange])
        }
        guard values.count == 2 else { return false }

        let hasFraction = text.contains(".")
        let hasOutOfRange = values.contains { abs($0) > 90 }
        return hasFraction || hasOutOfRange || text.contains("°") || text.contains("度")
    }
}
