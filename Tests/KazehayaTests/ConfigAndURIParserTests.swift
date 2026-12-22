import XCTest
@testable import Kazehaya

final class ConfigAndURIParserTests: XCTestCase {
    func testParseAndSerializePortRangeAndQUICLook() throws {
        let raw = "tsubasa://s3cr3t-pass@edge.example.net:15300-15307?look=quic&sni=cloudflare.com&paths=6#Tokyo-Edge"
        let parsed = try TsubasaURIParser.parse(raw)

        XCTAssertEqual(parsed.password, "s3cr3t-pass")
        XCTAssertEqual(parsed.profile.name, "Tokyo-Edge")
        XCTAssertEqual(parsed.profile.serverHost, "edge.example.net")
        XCTAssertEqual(parsed.profile.serverPortSpec, "15300-15307")
        XCTAssertTrue(parsed.profile.isUsingPortRange)
        XCTAssertEqual(parsed.profile.appearance, .quic)
        XCTAssertEqual(parsed.profile.lookSNI, "cloudflare.com")
        XCTAssertEqual(parsed.profile.paths, 6)

        let roundTrip = TsubasaURIParser.serialize(profile: parsed.profile, password: parsed.password)
        let reparsed = try TsubasaURIParser.parse(roundTrip)
        XCTAssertEqual(reparsed.profile.formattedEndpoint, "edge.example.net:15300-15307")
        XCTAssertEqual(reparsed.password, "s3cr3t-pass")
    }

    func testParseIPv6AndRelayViaParameter() throws {
        let raw = "tsubasa://own-pw@[2001:db8::8]:15300?via=relay-pw&obfs=1#RelayHome"
        let parsed = try TsubasaURIParser.parse(raw)

        XCTAssertEqual(parsed.profile.serverHost, "2001:db8::8")
        XCTAssertEqual(parsed.profile.serverPortSpec, "15300")
        XCTAssertEqual(parsed.relayChainPassword, "relay-pw")
        XCTAssertEqual(parsed.profile.appearance, .obfs)
    }

    func testYamabikoTOMLGenerationDisablesCCAndEscapesStrings() {
        let node = NodeProfile(
            name: "HK-Main",
            serverHost: "hk.example.org",
            serverPortSpec: "15300-15303",
            paths: 4,
            fecEnabled: true,
            streamsEnabled: true,
            appearance: .obfs,
            maxUploadRate: "50M"
        )
        let toml = ConfigGenerator.generateYamabikoTOML(
            node: node,
            password: "pw\"with\\quote",
            relayChainPassword: nil,
            mode: .systemProxy,
            routing: RoutingSettings(domesticCountry: .cn),
            settings: AppSettings(socksListenPort: 1080, controlPort: 9301),
            includePasswordInFile: true
        )

        XCTAssertTrue(toml.contains(#"exits = ["HK-Main=hk.example.org:15300-15303"]"#))
        XCTAssertTrue(toml.contains(#"socks-listen = "127.0.0.1:1080""#))
        XCTAssertFalse(toml.contains("tun-addr ="))
        XCTAssertTrue(toml.contains("[cc]\nenabled = false"))
        XCTAssertTrue(toml.contains(#"max-rate = "50M""#))
    }

    func testTelemetryLogParserExtractsDropRangeAndLoss() {
        var metrics = RuntimeMetrics()
        TelemetryLogParser.enrich(metrics: &metrics, fromLogLine: "sizing: path mtu 1412, avoiding dropped size range 1180..1242")
        TelemetryLogParser.enrich(metrics: &metrics, fromLogLine: "fec: wire loss 18.4% -> delivered loss 0.02%")

        XCTAssertEqual(metrics.detectedMTU, 1412)
        XCTAssertEqual(metrics.avoidedSizeRange, "1180..1242 B")
        XCTAssertEqual(metrics.rawLossPercent, 18.4)
        XCTAssertEqual(metrics.effectiveLossPercent, 0.02)
    }
}
