import Foundation

/// Finds the encyclopedia entries a question mentions, by model name ("iPhone 17 Pro")
/// or chip ("A18"). Plain text matching, so the results never depend on the language model.
enum DeviceSearch {
    static func devices(mentionedIn question: String, catalog: [Device], limit: Int = 4) -> [Device] {
        var text = " \(normalize(question)) "
        var found: [Device] = []

        // Longest first, and matched text is consumed, so "iPhone 17 Pro Max"
        // doesn't also match "iPhone 17 Pro" and "iPhone 17".
        func collect(_ keys: (Device) -> Set<String>) {
            var devicesByKey: [String: [Device]] = [:]
            for device in catalog {
                for key in keys(device) { devicesByKey[key, default: []].append(device) }
            }
            for key in devicesByKey.keys.sorted(by: { ($0.count, $0) > ($1.count, $1) }) {
                guard text.contains(" \(key) ") else { continue }
                text = text.replacingOccurrences(of: " \(key) ", with: " | ")
                for device in (devicesByKey[key] ?? []).reversed() where !found.contains(where: { $0.id == device.id }) {
                    found.append(device)
                }
            }
        }

        collect(nameKeys)
        collect(chipKeys)
        return Array(found.prefix(limit))
    }

    private static func nameKeys(_ device: Device) -> Set<String> {
        let full = normalize(device.name)
        let base = normalize(device.name.replacingOccurrences(of: "\\(.*\\)", with: "", options: .regularExpression))
        let family = base.replacingOccurrences(of: " [0-9]+ inch$", with: "", options: .regularExpression)
        // A bare "iPhone" or "iPad" means the user's own device, not the first model.
        return Set([full, base, family]).subtracting(["iphone", "ipad"])
    }

    private static func chipKeys(_ device: Device) -> Set<String> {
        let full = normalize(device.chip)
        return [full, full.replacingOccurrences(of: " (bionic|fusion)$", with: "", options: .regularExpression)]
    }

    private static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\b(iphone|ipad)([0-9])", with: "$1 $2", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
