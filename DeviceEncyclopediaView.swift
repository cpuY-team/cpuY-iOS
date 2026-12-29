import SwiftUI

struct DeviceEncyclopediaView: View {
    @State private var devices: [Device] = []
    @State private var search = ""
    @State private var failedToLoad = false
    private let currentDeviceName = DeviceIdentity.current.marketingName

    private var matchingDevices: [Device] {
        guard !search.isEmpty else { return devices }
        return devices.filter {
            $0.name.localizedStandardContains(search) || $0.chip.localizedStandardContains(search)
        }
    }

    var body: some View {
        List {
            let matches = matchingDevices
            deviceSection("iPhone", devices: matches.filter { $0.name.hasPrefix("iPhone") })
            deviceSection("iPad", devices: matches.filter { $0.name.hasPrefix("iPad") })
        }
        .overlay {
            if failedToLoad {
                ContentUnavailableView("Encyclopedia Unavailable", systemImage: "book.closed")
            } else if !search.isEmpty && matchingDevices.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Model or chip")
        .navigationTitle("Encyclopedia")
        .navigationBarTitleDisplayMode(.inline)
        .task { loadDevices() }
    }

    @ViewBuilder
    private func deviceSection(_ title: String, devices: [Device]) -> some View {
        if !devices.isEmpty {
            Section(title) {
                ForEach(devices) { device in
                    deviceRow(device)
                }
            }
        }
    }

    private func deviceRow(_ device: Device) -> some View {
        NavigationLink {
            DeviceDetailView(device: device)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(device.name).font(.headline)
                    Text("\(String(device.year)) · \(device.chip)").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if device.name == currentDeviceName {
                    HighlightBadge()
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func loadDevices() {
        guard let url = Bundle.main.url(forResource: "devices", withExtension: "json") else {
            failedToLoad = true
            return
        }
        do {
            let catalog = try JSONDecoder().decode([Device].self, from: Data(contentsOf: url))
            devices = catalog.reversed().sorted { $0.year > $1.year }
            failedToLoad = false
        } catch {
            failedToLoad = true
        }
    }
}
