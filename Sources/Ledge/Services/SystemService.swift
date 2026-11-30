import AppKit
import IOKit.ps
import IOKit.pwr_mgt

/// Battery state (with a plug-in event for the charging Live Activity),
/// keep-awake, and the system color sampler.
@MainActor
final class SystemService: ObservableObject {
    @Published private(set) var batteryLevel: Int?      // nil on desktops
    @Published private(set) var isCharging = false
    @Published private(set) var onAC = false
    @Published private(set) var keepAwake = false
    @Published private(set) var lastColor: String?

    var onPluggedIn: (() -> Void)?

    private var assertion: IOPMAssertionID = 0
    private var runLoopSource: CFRunLoopSource?

    init() {
        readPower(initial: true)
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let me = Unmanaged<SystemService>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.readPower(initial: false) }
        }, context)?.takeRetainedValue() {
            runLoopSource = src
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        }
    }

    private func readPower(initial: Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        let wasAC = onAC
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            if let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 {
                batteryLevel = Int((Double(cur) / Double(max) * 100).rounded())
            }
            isCharging = d[kIOPSIsChargingKey] as? Bool ?? false
            onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        }
        if !initial, onAC, !wasAC { onPluggedIn?() }
    }

    func toggleKeepAwake() {
        if keepAwake {
            IOPMAssertionRelease(assertion)
            keepAwake = false
        } else {
            let ok = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Ledge keep awake" as CFString, &assertion)
            keepAwake = ok == kIOReturnSuccess
        }
    }

    /// Loupe that picks any pixel on screen; the hex value goes to the clipboard.
    func pickColor(copy: @escaping (String) -> Void) {
        NSColorSampler().show { [weak self] color in
            guard let c = color?.usingColorSpace(.sRGB) else { return }
            let hex = String(format: "#%02X%02X%02X",
                             Int((c.redComponent * 255).rounded()),
                             Int((c.greenComponent * 255).rounded()),
                             Int((c.blueComponent * 255).rounded()))
            MainActor.assumeIsolated {
                self?.lastColor = hex
                copy(hex)
            }
        }
    }
}
