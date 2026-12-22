import Foundation

public struct AppSettings: Codable, Equatable, Sendable {
    public var socksListenPort: Int
    public var controlPort: Int
    public var metricsPort: Int
    public var tunBackend: TUNBackend
    public var customYamabikoPath: String
    public var customTsubasaClientPath: String
    public var customTsubasaTunPath: String
    public var showDockIcon: Bool
    public var verboseCoreLogging: Bool
    public var autoConnectOnLaunch: Bool

    public init(
        socksListenPort: Int = 1080,
        controlPort: Int = 9301,
        metricsPort: Int = 9302,
        tunBackend: TUNBackend = .yamabiko,
        customYamabikoPath: String = "",
        customTsubasaClientPath: String = "",
        customTsubasaTunPath: String = "",
        showDockIcon: Bool = false,
        verboseCoreLogging: Bool = true,
        autoConnectOnLaunch: Bool = false
    ) {
        self.socksListenPort = socksListenPort
        self.controlPort = controlPort
        self.metricsPort = metricsPort
        self.tunBackend = tunBackend
        self.customYamabikoPath = customYamabikoPath
        self.customTsubasaClientPath = customTsubasaClientPath
        self.customTsubasaTunPath = customTsubasaTunPath
        self.showDockIcon = showDockIcon
        self.verboseCoreLogging = verboseCoreLogging
        self.autoConnectOnLaunch = autoConnectOnLaunch
    }
}
