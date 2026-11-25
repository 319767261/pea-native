import CoreLocation
import XCTest
@testable import RoamControl

final class CoordinateToolkitTests: XCTestCase {
    private func assertNear(
        _ actual: CLLocationCoordinate2D,
        latitude: Double,
        longitude: Double,
        tolerance: Double = 1e-5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(actual.latitude, latitude, accuracy: tolerance, file: file, line: line)
        XCTAssertEqual(actual.longitude, longitude, accuracy: tolerance, file: file, line: line)
    }

    // MARK: - Parsing

    func testParsesLatitudeFirstPair() throws {
        let parsed = try XCTUnwrap(CoordinateToolkit.parseLine("31.2304, 121.4737"))
        XCTAssertEqual(parsed.latitude, 31.2304, accuracy: 1e-9)
        XCTAssertEqual(parsed.longitude, 121.4737, accuracy: 1e-9)
        XCTAssertFalse(parsed.swapped)
    }

    /// AutoNavi and Tencent copy "longitude,latitude"; only the out-of-range half
    /// makes that unambiguous, which is exactly what the parser keys on.
    func testSwapsLongitudeFirstPair() throws {
        let parsed = try XCTUnwrap(CoordinateToolkit.parseLine("121.4737,31.2304"))
        XCTAssertEqual(parsed.latitude, 31.2304, accuracy: 1e-9)
        XCTAssertEqual(parsed.longitude, 121.4737, accuracy: 1e-9)
        XCTAssertTrue(parsed.swapped)
    }

    func testParsesHemisphereSuffix() throws {
        let parsed = try XCTUnwrap(CoordinateToolkit.parseLine("31.2304N, 121.4737E"))
        XCTAssertEqual(parsed.latitude, 31.2304, accuracy: 1e-9)
        XCTAssertEqual(parsed.longitude, 121.4737, accuracy: 1e-9)
    }

    func testParsesNegativeHemisphere() throws {
        let parsed = try XCTUnwrap(CoordinateToolkit.parseLine("39.9087S, 116.3975W"))
        XCTAssertEqual(parsed.latitude, -39.9087, accuracy: 1e-9)
        XCTAssertEqual(parsed.longitude, -116.3975, accuracy: 1e-9)
    }

    func testParsesDegreesMinutesSeconds() throws {
        let parsed = try XCTUnwrap(CoordinateToolkit.parseLine("39°54'31.4\"N, 116°23'50.9\"E"))
        XCTAssertEqual(parsed.latitude, 39.90872, accuracy: 2e-4)
        XCTAssertEqual(parsed.longitude, 116.39747, accuracy: 2e-4)
    }

    func testParsesChineseDegreeSymbols() throws {
        let parsed = try XCTUnwrap(CoordinateToolkit.parseLine("31度13分49.4秒N 121度28分25.3秒E"))
        XCTAssertEqual(parsed.latitude, 31.23039, accuracy: 2e-4)
    }

    func testKeepsLeadingLabel() throws {
        let parsed = try XCTUnwrap(CoordinateToolkit.parseLine("人民广场, 31.2304, 121.4737"))
        XCTAssertEqual(parsed.name, "人民广场")
        XCTAssertEqual(parsed.latitude, 31.2304, accuracy: 1e-9)
    }

    func testParsesOnePerLine() {
        let text = """
        家, 31.2304, 121.4737
        公司 39.9087 116.3975
        无效行
        外滩	31.2397	121.4900
        """
        let items = CoordinateToolkit.parse(text)
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items.first?.name, "家")
        XCTAssertEqual(items.last?.name, "外滩")
    }

    // MARK: - Share links

    func testParsesAmapPositionAndDetectsDatum() throws {
        let parsed = try XCTUnwrap(
            CoordinateToolkit.parseShareLink("https://uri.amap.com/marker?position=121.4737,31.2304")
        )
        XCTAssertEqual(parsed.latitude, 31.2304, accuracy: 1e-9)
        XCTAssertEqual(parsed.longitude, 121.4737, accuracy: 1e-9)
        XCTAssertEqual(parsed.suggestedDatum, .gcj02)
    }

    func testParsesAppleLLAsWGS84() throws {
        let parsed = try XCTUnwrap(
            CoordinateToolkit.parseShareLink("https://maps.apple.com/?ll=31.2304,121.4737")
        )
        XCTAssertEqual(parsed.suggestedDatum, .wgs84)
    }

    func testParsesBaiduLatLngAsBD09() throws {
        let parsed = try XCTUnwrap(
            CoordinateToolkit.parseShareLink("https://map.baidu.com/?latlng=31.2304,121.4737")
        )
        XCTAssertEqual(parsed.suggestedDatum, .bd09)
    }

    func testParsesGeoURI() throws {
        let parsed = try XCTUnwrap(CoordinateToolkit.parseShareLink("geo:31.2304,121.4737"))
        XCTAssertEqual(parsed.latitude, 31.2304, accuracy: 1e-9)
    }

    // MARK: - Search field interpretation

    func testInterpretAcceptsCoordinate() {
        guard case .coordinate = CoordinateToolkit.interpret("31.2304,121.4737") else {
            return XCTFail("expected a coordinate")
        }
    }

    func testInterpretAcceptsBareIntegerPair() {
        guard case .coordinate = CoordinateToolkit.interpret("1,2") else {
            return XCTFail("the search field has always accepted this")
        }
    }

    func testInterpretLeavesPlaceNamesAlone() {
        XCTAssertEqual(CoordinateToolkit.interpret("人民广场"), .notCoordinates)
        XCTAssertEqual(CoordinateToolkit.interpret("2024,2025"), .notCoordinates)
        XCTAssertEqual(CoordinateToolkit.interpret("   "), .notCoordinates)
    }

    func testInterpretFlagsOutOfRange() {
        XCTAssertEqual(CoordinateToolkit.interpret("91.0,181.0"), .invalid)
    }

    // MARK: - Conversion

    func testWGS84ToGCJ02MatchesKnownTiananmen() {
        let converted = CoordinateToolkit.convert(
            CLLocationCoordinate2D(latitude: 39.908722, longitude: 116.397499),
            from: .wgs84,
            to: .gcj02
        )
        assertNear(converted, latitude: 39.91012550007891, longitude: 116.4037425752605)
    }

    func testGCJ02RoundTripStaysUnderHalfMeter() {
        let gcj = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let wgs = CoordinateToolkit.convert(gcj, from: .gcj02, to: .wgs84)
        let restored = CoordinateToolkit.convert(wgs, from: .wgs84, to: .gcj02)
        XCTAssertLessThan(CoordinateToolkit.distance(from: gcj, to: restored), 0.5)
    }

    func testBD09RoundTripStaysUnderOneMeter() {
        let gcj = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let bd = CoordinateToolkit.convert(gcj, from: .gcj02, to: .bd09)
        let restored = CoordinateToolkit.convert(bd, from: .bd09, to: .gcj02)
        XCTAssertLessThan(CoordinateToolkit.distance(from: gcj, to: restored), 1)
    }

    func testBD09SitsAboutAKilometreFromGCJ02() {
        let gcj = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let bd = CoordinateToolkit.convert(gcj, from: .gcj02, to: .bd09)
        let offset = CoordinateToolkit.distance(from: gcj, to: bd)
        XCTAssertGreaterThan(offset, 500)
        XCTAssertLessThan(offset, 1_500)
    }

    func testOutsideChinaIsNotOffset() {
        let tokyo = CLLocationCoordinate2D(latitude: 35.681236, longitude: 139.767125)
        assertNear(
            CoordinateToolkit.convert(tokyo, from: .wgs84, to: .gcj02),
            latitude: tokyo.latitude,
            longitude: tokyo.longitude
        )
    }

    // MARK: - Measurement and formatting

    func testDistanceBetweenBeijingAndShanghai() {
        let beijing = CLLocationCoordinate2D(latitude: 39.9087, longitude: 116.3975)
        let shanghai = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let distance = CoordinateToolkit.distance(from: beijing, to: shanghai)
        XCTAssertGreaterThan(distance, 1_060_000)
        XCTAssertLessThan(distance, 1_075_000)
    }

    func testBearingDueEast() {
        let start = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        let end = CLLocationCoordinate2D(latitude: 0, longitude: 1)
        XCTAssertEqual(CoordinateToolkit.bearing(from: start, to: end), 90, accuracy: 0.01)
    }

    func testDistanceTextSwitchesUnits() {
        XCTAssertEqual(CoordinateToolkit.distanceText(800), "800 m")
        XCTAssertEqual(CoordinateToolkit.distanceText(1_500), "1.50 km")
        XCTAssertEqual(CoordinateToolkit.distanceText(12_340), "12.3 km")
    }

    func testDegreesMinutesSecondsFormatting() {
        let north = CoordinateToolkit.degreesMinutesSeconds(31.2304, isLatitude: true)
        XCTAssertTrue(north.hasPrefix("31°13'49"), north)
        XCTAssertTrue(north.hasSuffix("N"), north)

        let west = CoordinateToolkit.degreesMinutesSeconds(-121.4737, isLatitude: false)
        XCTAssertTrue(west.hasSuffix("W"), west)
    }
}
