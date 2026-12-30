// SPDX-License-Identifier: GPL-2.0-or-later
// Turns JIT on for the launcher. A process cannot debug itself, so this is an app extension: a
// second process, which the launcher starts by its bundle identifier (jit.mm). StikJIT does the
// work: it connects to this iPhone's own debug service with the pairing file, attaches to the
// launcher and answers its breakpoint calls (recomp_program.c) until the launcher lets it go.
import Foundation
import StikJIT

private struct Problem: LocalizedError {
    let errorDescription: String?
}

private struct Request {
    let turnOn: Bool  // else only check that everything is ready
    let process: Int32
    let pairing: Data
    let ports: [UInt16]  // where the debug service may be, best first

    init(_ item: Any?) throws {
        guard let data = (item as? NSExtensionItem)?.userInfo?["request"] as? Data,
              let values = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let action = values["action"] as? String, let process = values["process"] as? Int,
              let pairing = values["pairing"] as? Data, let ports = values["ports"] as? [Int]
        else { throw Problem(errorDescription: "The JIT helper got an incomplete request.") }
        turnOn = action == "enable"
        self.process = Int32(process)
        self.pairing = pairing
        self.ports = ports.compactMap(UInt16.init(exactly:))
    }
}

private func run(_ request: Request) throws {
    let files = FileManager.default
    let folder = files.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("JIT", isDirectory: true)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    // StikJIT reads the pairing from a file. It is a key to this iPhone, so it does not stay there.
    let pairing = folder.appendingPathComponent("pairing-\(UUID().uuidString).plist")
    try request.pairing.write(to: pairing, options: [.atomic, .completeFileProtection])
    defer { try? files.removeItem(at: pairing) }

    // Apple's developer disk image is downloaded once and mounted when iOS has none.
    let image = DDIPaths.default(in: folder)
    var reason: String?
    for port in request.ports {
        let service = StikJIT.Configuration(rsdPort: port)
        switch StikJIT.prepareDevice(pairingFile: pairing, paths: image, configuration: service) {
        case .ready:
            if request.turnOn {
                // Returns when the launcher has sent the "detach" call.
                try StikJIT.enableJIT(targetPID: request.process, pairingFile: pairing, ddiPaths: image,
                                      configuration: service, script: .universal, forceScript: true)
            }
            return
        case .preparationFailed(let why):
            throw Problem(errorDescription: why)
        case .unreachable(let why):
            reason = reason ?? why
        @unknown default:
            reason = reason ?? "StikJIT gave an unknown answer."
        }
    }
    throw Problem(errorDescription: reason ?? "This iPhone's debug service was not found.")
}

@objc(JITHelper)
final class JITHelper: NSObject, NSExtensionRequestHandling {
    private static let queue = DispatchQueue(label: "jit")

    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first
        Self.queue.async {
            var problem = ""
            do { try run(Request(item)) } catch { problem = error.localizedDescription }
            let answer = NSExtensionItem()
            answer.userInfo = ["problem": problem]
            context.completeRequest(returningItems: [answer])
        }
    }
}
