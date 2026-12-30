// SPDX-License-Identifier: GPL-2.0-or-later
// A made-up StikJIT for the simulator: the test of the helper process sees what the helper passes on.
import Foundation

public struct DDIPaths {
    public static func `default`(in directory: URL) -> DDIPaths { DDIPaths() }
}

public struct StandIn: LocalizedError {
    public let errorDescription: String?
}

public enum StikJIT {
    public struct DeviceSecurityState {}
    public enum JITReadiness {
        case unreachable(reason: String)
        case preparationFailed(reason: String)
        case ready(DeviceSecurityState)
    }
    public enum Script { case universal }
    public struct Configuration {
        let port: UInt16
        public init(rsdPort: UInt16) { port = rsdPort }
    }
    // The service "answers" at 49152 only, the port the launcher tries last.
    public static func prepareDevice(pairingFile: URL, paths: DDIPaths, configuration: Configuration) -> JITReadiness {
        let text = (try? String(contentsOf: pairingFile, encoding: .utf8)) ?? "no file"
        if configuration.port != 49152 { return .unreachable(reason: "port \(configuration.port)") }
        return text == "good" ? .ready(DeviceSecurityState()) : .preparationFailed(reason: "pairing: \(text)")
    }
    public static func enableJIT(targetPID: Int32, pairingFile: URL, ddiPaths: DDIPaths, configuration: Configuration,
                                 script: Script, forceScript: Bool) throws {
        throw StandIn(errorDescription: "attach \(targetPID) at \(configuration.port), own process \(getpid() != targetPID)")
    }
}
