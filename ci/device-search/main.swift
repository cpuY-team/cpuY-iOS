// Checks DeviceSearch against the real devices.json. Built with swiftc, no simulator needed.
import Foundation

let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let catalog = try JSONDecoder().decode([Device].self, from: data)
let cases: [(question: String, expected: Set<String>)] = [
    ("Quel est mon capteur photo principal ?", []),
    ("Quelle est la batterie de mon iPad ?", []),
    ("Combien de RAM a mon iPhone ?", []),
    ("Compare mon iPhone avec l'iPhone 17 Pro Max", ["iPhone 17 Pro Max"]),
    ("iphone17 ou iPhone 17 Pro ?", ["iPhone 17", "iPhone 17 Pro"]),
    ("Does the iPhone SE have Face ID?", ["iPhone SE (1st generation)", "iPhone SE (2nd generation)", "iPhone SE (3rd generation)"]),
    ("RAM de l'iPad Pro", ["iPad Pro 11-inch (M5)", "iPad Pro 13-inch (M5)"]),
    ("Quels appareils ont la puce A18 Pro ?", ["iPhone 16 Pro", "iPhone 16 Pro Max"]),
    ("Which devices use the A19?", ["iPhone 17", "iPhone 17e"])
]
var failures = 0
for (question, expected) in cases {
    let found = Set(DeviceSearch.devices(mentionedIn: question, catalog: catalog).map(\.name))
    print(found == expected ? "PASS" : "FAIL", question, "->", found.sorted())
    if found != expected { failures += 1 }
}
exit(failures == 0 ? 0 : 1)
