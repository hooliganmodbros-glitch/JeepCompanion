import SwiftUI

struct StatusView: View {
    @EnvironmentObject private var vehicle: VehicleModel
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            List {
                if vehicle.isDemo {
                    SimulatedBanner().listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }

                Section("Check engine") {
                    LabeledContent {
                        Text(vehicle.isConnected ? (vehicle.milOn ? "On" : "Off") : "—")
                            .foregroundStyle(vehicle.milOn ? Color.orange : .secondary)
                    } label: {
                        Label("Check engine light", systemImage: "engine.combustion.fill")
                    }
                    LabeledContent {
                        Text(vehicle.incompleteMonitors.map { $0 == 0 ? "All complete" : "\($0) not ready" } ?? "—")
                            .foregroundStyle((vehicle.incompleteMonitors ?? 0) > 0 ? Color.orange : .secondary)
                    } label: {
                        Label("Emissions readiness", systemImage: "checklist")
                    }
                    LabeledContent {
                        let oil = (vehicle.storedCodes + vehicle.pendingCodes).filter { DTCInfo.oilCodes.contains($0) }
                        Text(vehicle.isConnected ? (oil.isEmpty ? "None" : oil.joined(separator: ", ")) : "—")
                            .foregroundStyle(oil.isEmpty ? Color.secondary : Color.red)
                    } label: {
                        let oilLit = (vehicle.storedCodes + vehicle.pendingCodes).contains { DTCInfo.oilCodes.contains($0) }
                        HStack(spacing: 10) {
                            WarningLamp(light: WarningLight(
                                id: "oil", symbol: "oilcan.fill", color: .red, lit: oilLit, title: "Oil",
                                detail: "Lights up for oil pressure or oil temperature trouble codes. The Jeep doesn't share live oil pressure or temperature over OBD-II."),
                                size: 16)
                                .frame(width: 34, height: 34)
                                .background(Color.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Text("Oil warning light")
                        }
                    }
                }

                Section {
                    if vehicle.storedCodes.isEmpty {
                        Text(vehicle.isConnected ? "None" : "Connect to read codes").foregroundStyle(.secondary)
                    }
                    ForEach(vehicle.storedCodes, id: \.self) { code in
                        CodeRow(code: code)
                    }
                } header: {
                    HStack {
                        Text("Stored trouble codes")
                        Spacer()
                        if vehicle.readingCodes { ProgressView().controlSize(.small) }
                    }
                } footer: {
                    if !vehicle.storedCodes.isEmpty {
                        Text("Press and hold a code to ignore it on the Dashboard. Ignoring only hides it in this app; the Jeep still has it stored.")
                    }
                }

                if !vehicle.pendingCodes.isEmpty {
                    Section {
                        ForEach(vehicle.pendingCodes, id: \.self) { code in CodeRow(code: code) }
                    } header: {
                        Text("Pending codes")
                    } footer: {
                        Text("Seen once but not confirmed yet. They don't turn on the check engine light.")
                    }
                }

                if vehicle.isConnected {
                    Section {
                        Button("Read codes again", systemImage: "arrow.clockwise") {
                            Task { await vehicle.refreshCodes() }
                        }
                        .disabled(vehicle.readingCodes)
                        Button("Clear codes", systemImage: "trash", role: .destructive) { confirmClear = true }
                            .disabled(vehicle.storedCodes.isEmpty && vehicle.pendingCodes.isEmpty)
                    }
                }

                Section("Vehicle") {
                    LabeledContent("VIN", value: vehicle.vin ?? "—")
                        .textSelection(.enabled)
                    LabeledContent("Protocol", value: vehicle.protocolName.isEmpty ? "—" : vehicle.protocolName)
                    LabeledContent("Battery at OBD port", value: vehicle.adapterVoltage.map { "\($0.formatted(.number.precision(.fractionLength(1)))) V" } ?? "—")
                    LabeledContent("Readings this Jeep reports", value: vehicle.mode == .live ? "\(vehicle.supported.count)" : "—")
                }

                Section {
                    LabeledContent("Tire pressure", value: "Not available")
                    LabeledContent("Transfer case 4H/4L", value: "Not available")
                    LabeledContent("Oil pressure", value: "Not available")
                    LabeledContent("Odometer", value: "Not available")
                } header: {
                    Text("Not readable over OBD-II")
                } footer: {
                    Text("The 2021 Gladiator's Secure Gateway blocks these from standard OBD-II tools, so the app doesn't show them.")
                }
            }
            .navigationTitle("Status")
            .connectionToolbar("Status")
            .refreshable { await vehicle.refreshCodes() }
            .confirmationDialog("Clear all trouble codes?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear codes", role: .destructive) { Task { await vehicle.clearCodes() } }
            } message: {
                Text("This turns off the check engine light and resets emissions readiness. The codes come back if the problem is still there. Do this with the engine off and the key on.")
            }
        }
    }
}

struct CodeRow: View {
    @EnvironmentObject private var vehicle: VehicleModel
    let code: String

    private var isIgnored: Bool { vehicle.ignoredCodes.contains(code) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(code).font(.headline.monospaced())
                if isIgnored {
                    Label("Ignored", systemImage: "eye.slash")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }
                Spacer()
                Text(DTCInfo.system(for: code)).font(.caption).foregroundStyle(.secondary)
            }
            Text(DTCInfo.describe(code)).font(.subheadline)
            if let url = DTCInfo.videoSearchURL(for: code) {
                Link(destination: url) {
                    Label("Repair videos", systemImage: "play.rectangle.fill").font(.subheadline)
                }
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            if isIgnored {
                Button("Show on Dashboard again", systemImage: "eye") { vehicle.stopIgnoring(code) }
            } else {
                Button("Ignore on Dashboard", systemImage: "eye.slash") { vehicle.ignore(code) }
            }
        }
    }
}
