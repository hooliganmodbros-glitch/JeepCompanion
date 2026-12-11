import SwiftUI

@main
struct JeepCompanionApp: App {
    @StateObject private var vehicle = VehicleModel()
    @StateObject private var motion = MotionModel()
    @StateObject private var gps = GPSHeading()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vehicle)
                .environmentObject(motion)
                .environmentObject(gps)
                .environment(\.motionRef, motion)
                .onAppear { motion.start(); gps.start() }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                motion.start()
                gps.start()
                Task { await vehicle.autoConnect() }
            case .background:
                motion.stop()
                gps.stop()
            default:
                break
            }
        }
    }
}
