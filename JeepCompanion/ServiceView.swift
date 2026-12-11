import SwiftUI

/// Maintenance schedule from the simulator. "Jeep" items follow Jeep's published guidance;
/// "Est." items are typical or off-road severe-use estimates. Confirm against the owner's manual.
struct ServiceItem: Identifiable {
    let id: String
    let name: String
    let every: Double        // miles
    let importance: Int      // 4 critical … 1 low
    let note: String
    let source: String       // "Jeep" or "Est."

    static let all: [ServiceItem] = [
        .init(id: "oil", name: "Engine oil and filter", every: 5000, importance: 4, note: "0W-20 full synthetic (MS-6395). Jeep's oil change indicator may allow longer; 5,000 is a conservative off-road figure.", source: "Jeep"),
        .init(id: "brk", name: "Brake pads, rotors, hoses and parking brake check", every: 5000, importance: 4, note: "Jeep calls for this check with each oil change.", source: "Jeep"),
        .init(id: "trans", name: "Automatic transmission fluid and filter", every: 60000, importance: 3, note: "Jeep lists roughly 100,000 mi; shortened for towing and off-road use.", source: "Est."),
        .init(id: "bfluid", name: "Brake fluid flush", every: 30000, importance: 3, note: "Also at least every 2 to 3 years, since it absorbs moisture.", source: "Est."),
        .init(id: "susp", name: "Steering, suspension and driveline inspection", every: 10000, importance: 3, note: "Ball joints, tie rods, bushings, u-joints, skid plates. Also after hard trail days.", source: "Est."),
        .init(id: "axle", name: "Front and rear axle fluid", every: 30000, importance: 3, note: "Severe-use interval. Change sooner after deep water crossings.", source: "Est."),
        .init(id: "tcase", name: "Transfer case fluid", every: 30000, importance: 3, note: "Severe-use interval for off-road and towing.", source: "Est."),
        .init(id: "cool", name: "Engine coolant", every: 100000, importance: 3, note: "Jeep's schedule brings this up around 100,000 mi.", source: "Jeep"),
        .init(id: "rot", name: "Tire rotation", every: 5000, importance: 2, note: "Also check pressures and tread. Big off-road tires wear unevenly.", source: "Jeep"),
        .init(id: "bat", name: "Battery and terminal inspection", every: 5000, importance: 2, note: "Jeep checks the battery at each oil change. Matters more with winch and accessory loads.", source: "Jeep"),
        .init(id: "air", name: "Engine air filter", every: 15000, importance: 2, note: "Normal driving is longer. Check often in dust and replace when dirty.", source: "Est."),
        .init(id: "plug", name: "Spark plugs", every: 100000, importance: 2, note: "3.6L V6. Jeep's schedule brings this up around 100,000 mi.", source: "Jeep"),
        .init(id: "align", name: "Wheel alignment check", every: 10000, importance: 2, note: "Lift and big tires make alignment drift more likely.", source: "Est."),
        .init(id: "belt", name: "Drive belt inspection", every: 50000, importance: 2, note: "Look for cracks and glazing; replace as needed.", source: "Est."),
        .init(id: "cabin", name: "Cabin air filter", every: 20000, importance: 1, note: "Sooner if you drive dusty roads.", source: "Est."),
        .init(id: "wiper", name: "Wiper blades", every: 15000, importance: 1, note: "Replace when they streak.", source: "Est."),
    ]

    static let importanceLabel = ["", "Low", "Medium", "High", "Critical"]
    static let importanceColor: [Color] = [.gray, .gray, .brown, .orange, .red]
}

struct ServiceStatus: Identifiable {
    let item: ServiceItem
    let dueAt: Double
    let remaining: Double
    let assumed: Bool        // never marked done: assumed done at its last scheduled mileage
    var id: String { item.id }
    var overdue: Bool { remaining < 0 }
}

/// Mileage each service was last done at, saved on the phone.
@MainActor
final class ServiceLog: ObservableObject {
    @Published private(set) var done: [String: Double] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(done), forKey: "serviceDone") }
    }

    init() {
        done = UserDefaults.standard.data(forKey: "serviceDone")
            .flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } ?? [:]
    }

    func markDone(_ id: String, at miles: Double) { done[id] = miles.rounded(.down) }

    func status(odometer: Double) -> [ServiceStatus] {
        ServiceItem.all.map { s in
            let last = done[s.id]
            let base = last ?? (odometer / s.every).rounded(.down) * s.every
            let due = base + s.every
            return ServiceStatus(item: s, dueAt: due, remaining: due - odometer, assumed: last == nil)
        }
    }
}

struct ServiceSection: View {
    @EnvironmentObject private var vehicle: VehicleModel
    @StateObject private var log = ServiceLog()
    @State private var editingOdometer = false
    @State private var odometerText = ""
    @State private var showSoon = false
    @State private var showLater = false

    var body: some View {
        Section {
            LabeledContent {
                Button(vehicle.odometer.map { "\(miles($0)) mi" } ?? "Set") {
                    odometerText = vehicle.odometer.map { String(Int($0)) } ?? ""
                    editingOdometer = true
                }
                .monospacedDigit()
            } label: {
                Label("Odometer", systemImage: "road.lanes")
            }

            if let odo = vehicle.odometer {
                let all = log.status(odometer: odo)
                let attention = all.filter { $0.remaining <= 500 }.sorted(by: urgency)
                let soon = all.filter { $0.remaining > 500 && $0.remaining <= 5000 }.sorted(by: urgency)
                let later = all.filter { $0.remaining > 5000 }.sorted { $0.remaining < $1.remaining }

                ForEach(attention) { row($0, odometer: odo) }
                DisclosureGroup("Coming up in the next 5,000 mi (\(soon.count))", isExpanded: $showSoon) {
                    ForEach(soon) { row($0, odometer: odo) }
                }
                DisclosureGroup("Later (\(later.count))", isExpanded: $showLater) {
                    ForEach(later) { row($0, odometer: odo) }
                }
            } else {
                Text("Enter the mileage from your dash to see what's due. The Jeep doesn't share its odometer over OBD-II, so the app adds miles from the speed reading while connected.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Service")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Jeep: matches Jeep's published schedule. Est.: a typical or off-road severe-use estimate. Confirm against your owner's manual. Tap Done when a service is finished; until then each item is assumed done at its last scheduled mileage. Re-sync the odometer with the dash now and then.")
                Link("Check open recalls for your VIN at nhtsa.gov", destination: URL(string: "https://www.nhtsa.gov/recalls")!)
            }
        }
        .alert("Odometer", isPresented: $editingOdometer) {
            TextField("Miles", text: $odometerText).keyboardType(.numberPad)
            Button("Save") {
                if let v = Double(odometerText.filter(\.isNumber)) { vehicle.setOdometer(v) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter the mileage shown on the dash.")
        }
    }

    private func urgency(_ a: ServiceStatus, _ b: ServiceStatus) -> Bool {
        if a.overdue != b.overdue { return a.overdue }
        if a.item.importance != b.item.importance { return a.item.importance > b.item.importance }
        return a.remaining < b.remaining
    }

    private func row(_ s: ServiceStatus, odometer: Double) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(s.item.name).font(.subheadline.weight(.semibold))
                }
                HStack(spacing: 6) {
                    Text(ServiceItem.importanceLabel[s.item.importance])
                        .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(ServiceItem.importanceColor[s.item.importance], in: Capsule())
                    Text(s.item.source)
                        .font(.caption2).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .overlay(Capsule().stroke(Color.secondary.opacity(0.4)))
                }
                Text(s.item.note).font(.caption).foregroundStyle(.secondary)
                statusText(s)
            }
            Spacer(minLength: 4)
            Button("Done") { log.markDone(s.item.id, at: odometer) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    /// "Overdue by … · due at …" as one line of text.
    private func statusText(_ s: ServiceStatus) -> Text {
        let when: Text
        if s.overdue {
            when = Text("Overdue by \(miles(-s.remaining)) mi").foregroundColor(.red).bold()
        } else if s.remaining <= 500 {
            when = Text("Due in \(miles(s.remaining)) mi").foregroundColor(.orange).bold()
        } else {
            when = Text("In \(miles(s.remaining)) mi")
        }
        let rest = Text(" · due at \(miles(s.dueAt)) mi\(s.assumed ? " · assumed up to date" : "")").foregroundColor(.secondary)
        return (when + rest).font(.caption)
    }

    private func miles(_ v: Double) -> String { Int(v.rounded()).formatted() }
}
