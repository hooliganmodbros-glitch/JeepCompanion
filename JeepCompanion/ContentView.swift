import SwiftUI
import CoreBluetooth

enum AppPage: Int, CaseIterable, Identifiable {
    case dashboard, offRoad, clinometer, camping, status
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .offRoad: return "Off-Road"
        case .clinometer: return "Clinometer"
        case .camping: return "Camping"
        case .status: return "Status"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .offRoad: return "mountain.2.fill"
        case .clinometer: return "safari.fill"
        case .camping: return "tent.fill"
        case .status: return "wrench.and.screwdriver.fill"
        }
    }
}

/// Screens you can swipe through in a loop: past Status comes Dashboard again, and the other way.
/// Dragging stretches with rubber-band resistance while the next screen is revealed through a mask
/// that grows from the edge; let go early and it springs back, go far enough (or flick) and it lands.
struct ContentView: View {
    @State private var page: AppPage = AppPage(rawValue: UserDefaults.standard.integer(forKey: Prefs.startPage.0)) ?? .dashboard
    @State private var target: AppPage?           // screen being revealed
    @State private var direction = 0              // +1 = next (from the right), −1 = previous (from the left)
    @State private var progress: CGFloat = 0      // 0 … 1 of the reveal
    @State private var axisIsHorizontal: Bool?
    @State private var settling = false
    @StateObject private var chrome = ChromeState()
    @StateObject private var briefing = StartupBriefing()
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Prefs.appearance.0) private var appearance = Prefs.appearance.1
    @AppStorage(Prefs.keepAwake.0) private var keepAwake = Prefs.keepAwake.1

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack {
                screen(page)
                    .offset(x: -CGFloat(direction) * progress * width * 0.22)   // slides back a little
                    .scaleEffect(1 - progress * 0.04)
                    .overlay(Color.black.opacity(Double(progress) * 0.3).allowsHitTesting(false))
                if let target, direction != 0 {
                    screen(target)
                        .mask(alignment: direction > 0 ? .trailing : .leading) {
                            RoundedRectangle(cornerRadius: 36 * (1 - progress), style: .continuous)
                                .frame(width: max(1, progress * width))
                                .frame(maxHeight: .infinity)
                        }
                        .shadow(color: .black.opacity(0.25), radius: 12)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(swipe(width: width))
            // Room to scroll the last items clear of the page bar when it shows.
            .contentMargins(.bottom, verticalSize == .compact ? 44 : 64, for: .scrollContent)
        }
        .overlay(alignment: .bottom) {
            PageBar(selected: settlingTarget ?? page, compact: verticalSize == .compact) { go(to: $0) }
                .opacity(chrome.visible ? 1 : 0)
                .offset(y: chrome.visible ? 0 : 16)
                .allowsHitTesting(chrome.visible)
        }
        .overlay(alignment: .bottom) {
            if briefing.asking {
                CampingQuestionCard(briefing: briefing) { go(to: .camping) }
                    .padding(.bottom, verticalSize == .compact ? 40 : 60)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: briefing.asking)
        .background(BriefingWatcher(briefing: briefing))
        .background(TouchWatcher(chrome: chrome))
        .environmentObject(chrome)
        .statusBarHidden(verticalSize == .compact || !chrome.visible)
        .persistentSystemOverlays(chrome.visible ? .automatic : .hidden)
        .background(Color(.systemGroupedBackground))
        .preferredColorScheme(colorScheme)
        .alertMonitor()
        .onAppear { UIApplication.shared.isIdleTimerDisabled = keepAwake }
        .onChange(of: keepAwake) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
    }

    /// While a reveal is landing, the tab bar already shows where it's going.
    private var settlingTarget: AppPage? { settling ? target : nil }

    @ViewBuilder
    private func screen(_ p: AppPage) -> some View {
        switch p {
        case .dashboard: DashboardView()
        case .offRoad: OffRoadView()
        case .clinometer: ClinometerView()
        case .camping: CampingView()
        case .status: StatusView()
        }
    }

    private func neighbor(_ step: Int) -> AppPage {
        let n = AppPage.allCases.count
        return AppPage(rawValue: ((page.rawValue + step) % n + n) % n)!
    }

    /// Resistance that grows the further you pull, like iOS overscroll.
    private func rubberBand(_ distance: CGFloat, width: CGFloat) -> CGFloat {
        1 - 1 / (1 + distance / (width * 0.9))
    }

    private func swipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { value in
                guard !settling else { return }
                if axisIsHorizontal == nil {
                    axisIsHorizontal = abs(value.translation.width) > abs(value.translation.height) * 1.3
                }
                guard axisIsHorizontal == true else { return }
                let dx = value.translation.width
                let newDirection = dx < 0 ? 1 : -1
                if newDirection != direction {
                    direction = newDirection
                    target = neighbor(newDirection)
                }
                progress = rubberBand(abs(dx), width: width)
            }
            .onEnded { value in
                defer { axisIsHorizontal = nil }
                guard !settling, direction != 0 else { return }
                let flick = abs(value.predictedEndTranslation.width) > width * 0.7
                    && (value.predictedEndTranslation.width < 0) == (direction > 0)
                if progress > 0.28 || flick {
                    land()
                } else {
                    // Not far enough: snap back with a little bounce
                    settling = true
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.55)) {
                        progress = 0
                    } completion: {
                        direction = 0
                        target = nil
                        settling = false
                    }
                }
            }
    }

    /// Tab bar taps: reveal the chosen screen from the side that's the shorter way round.
    private func go(to p: AppPage) {
        guard p != page, !settling else { return }
        let n = AppPage.allCases.count
        let forward = ((p.rawValue - page.rawValue) % n + n) % n
        direction = forward <= n / 2 ? 1 : -1
        target = p
        progress = 0
        land()
    }

    private func land() {
        settling = true
        let animation: Animation = reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.86)
        withAnimation(animation) {
            progress = 1
        } completion: {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                if let target { page = target }
                direction = 0
                progress = 0
                target = nil
                settling = false
            }
        }
    }
}

struct PageBar: View {
    var selected: AppPage
    var compact: Bool
    var onSelect: (AppPage) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppPage.allCases) { p in
                Button {
                    onSelect(p)
                } label: {
                    Group {
                        if compact {
                            Label(p.title, systemImage: p.symbol)
                                .labelStyle(.iconOnly)
                                .font(.system(size: 18))
                        } else {
                            VStack(spacing: 3) {
                                Image(systemName: p.symbol).font(.system(size: 20))
                                Text(p.title).font(.system(size: 10, weight: .medium))
                            }
                        }
                    }
                    .foregroundStyle(selected == p ? Color.accentColor : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, compact ? 6 : 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected == p ? .isSelected : [])
            }
        }
        .background(.bar, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Divider() }
        .animation(.snappy, value: selected)
        .sensoryFeedback(.selection, trigger: selected)
    }
}

// MARK: - Shared pieces

/// Floating title bar for every screen: Settings on the left, the screen name, the connection on the right.
/// It shows while you touch the screen and fades out after, so the screen is all content.
struct ConnectionToolbar: ViewModifier {
    let title: String
    @EnvironmentObject private var vehicle: VehicleModel
    @EnvironmentObject private var chrome: ChromeState
    @Environment(\.motionRef) private var motion
    @State private var showingConnect = false
    @State private var showingSettings = false

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .top) {
                header
                    .opacity(chrome.visible ? 1 : 0)
                    .offset(y: chrome.visible ? 0 : -12)
                    .allowsHitTesting(chrome.visible)
            }
            .sheet(isPresented: $showingConnect) {
                ConnectSheet(link: vehicle.link).environmentObject(vehicle)
            }
            .sheet(isPresented: $showingSettings) {
                if let motion {
                    SettingsView(vehicle: vehicle, motion: motion)
                }
            }
    }

    private var header: some View {
        ZStack {
            Text(title).font(.headline)
            HStack {
                Button { showingSettings = true } label: {
                    Image(systemName: "gearshape").font(.title3)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Settings")
                Spacer()
                connection
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
        .frame(maxWidth: .infinity)
        .background(.bar, ignoresSafeAreaEdges: .top)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private var connection: some View {
        switch vehicle.mode {
        case .connecting(let message):
            Menu {
                Text(message)
                Button("Stop waiting", systemImage: "xmark.circle", role: .destructive) {
                    vehicle.cancelConnecting()
                }
            } label: {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(message.contains("Waiting") ? "Waiting" : "Connecting").font(.subheadline)
                }
            }
        case .live, .demo:
            Menu {
                if vehicle.isDemo {
                    Button("Connect to adapter", systemImage: "antenna.radiowaves.left.and.right") {
                        vehicle.stopDemo(); showingConnect = true
                    }
                }
                Button("Disconnect", systemImage: "xmark.circle", role: .destructive) { vehicle.disconnect() }
            } label: {
                StatusPill()
            }
        case .disconnected:
            Button { showingConnect = true } label: {
                Label("Connect", systemImage: "antenna.radiowaves.left.and.right")
            }
        }
    }
}

extension View {
    func connectionToolbar(_ title: String) -> some View { modifier(ConnectionToolbar(title: title)) }
}

struct StatusPill: View {
    @EnvironmentObject private var vehicle: VehicleModel

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(vehicle.isDemo ? Color.orange : Color.green).frame(width: 8, height: 8)
            Text(vehicle.isDemo ? "Simulated" : "Live")
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.thinMaterial, in: Capsule())
    }
}

/// Shown at the top of any screen while demo data is on, so it can't be mistaken for the Jeep.
struct SimulatedBanner: View {
    @EnvironmentObject private var vehicle: VehicleModel

    var body: some View {
        if vehicle.isDemo {
            Label("Simulated data — not from your Jeep", systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Color.orange, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

/// Small rounded card used across the app.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Connect sheet

struct ConnectSheet: View {
    @EnvironmentObject private var vehicle: VehicleModel
    @ObservedObject var link: BLETransport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if case .unavailable(let message) = link.state {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    if link.discovered.isEmpty, link.state == .scanning {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Looking for adapters…").foregroundStyle(.secondary)
                        }
                    }
                    ForEach(link.discovered) { device in
                        Button {
                            vehicle.connect(device.peripheral)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: device.looksLikeOBD ? "car.fill" : "dot.radiowaves.left.and.right")
                                    .foregroundStyle(device.looksLikeOBD ? Color.accentColor : .secondary)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name).foregroundStyle(.primary)
                                    Text(signal(device.rssi)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if device.id == link.savedAdapterID {
                                    Text("Last used").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Nearby adapters")
                } footer: {
                    Text("Turn the key on. Don't pair the adapter in iPhone Settings. Choose it here instead. iPhones use the adapter's Bluetooth LE side.")
                }

                Section {
                    Button("Use simulated data", systemImage: "play.circle") {
                        vehicle.startDemo()
                        dismiss()
                    }
                } footer: {
                    Text("For trying the app away from the Jeep. Every screen is marked \"Simulated\" while it's on.")
                }
            }
            .navigationTitle("Connect")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { link.startScan() }
            .onDisappear { link.stopScan() }
        }
    }

    private func signal(_ rssi: Int) -> String {
        switch rssi {
        case (-60)...: return "Strong signal"
        case (-80)...: return "Good signal"
        default: return "Weak signal"
        }
    }
}
