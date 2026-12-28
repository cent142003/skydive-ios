import PhoneProbeCore
import SwiftUI
import UIKit

@main
struct PhoneProbeApp: App {
    init() {
        #if EXTERNAL_TUNNEL
        // A failed sweep is retried before any new export and blocks it on failure.
        do { try ProfileExport.shared.sweep() }
        catch { NSLog("Skydive profile cleanup pending") }
        #endif
        SessionActivity.clearPreviousSessions()
        ContinuedWork.shared.prepareConfiguration()
    }
    var body: some Scene {
        WindowGroup { GlideHome() }
    }
}
