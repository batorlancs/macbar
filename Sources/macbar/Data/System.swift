import AppKit
import Carbon
import CoreAudio
import IOKit.ps
import IOKit.pwr_mgt
import Network

/// Date and time, updated on the minute.
@MainActor
@Observable
final class Clock {
    static let shared = Clock()
    private(set) var date = ""
    private(set) var time = ""

    private let dateFormat = formatter("EEEMMMd")
    private let timeFormat = formatter("Hmm")

    private init() {
        Task {
            while true {
                update()
                let seconds = Date().timeIntervalSince1970
                try? await Task.sleep(for: .seconds(60 - seconds.truncatingRemainder(dividingBy: 60) + 0.05))
            }
        }
        for name in [NSWorkspace.didWakeNotification, .NSSystemClockDidChange] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
        }
    }

    private func update() {
        let now = Date()
        date = dateFormat.string(from: now)
        time = timeFormat.string(from: now)
    }

    /// The pieces in `template`, ordered and punctuated as the system
    /// clock does for the user's region.
    private static func formatter(_ template: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }
}

/// Battery charge, pushed by the power source notification.
@MainActor
@Observable
final class Battery {
    static let shared = Battery()
    /// nil on a Mac without a battery.
    private(set) var percent: Int?
    private(set) var onAC = false

    private init() {
        if let source = IOPSNotificationCreateRunLoopSource({ _ in
            Task { @MainActor in Battery.shared.update() }
        }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        every(60) { [weak self] in self?.update() }
    }

    private func update() {
        let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(snapshot).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  let capacity = info[kIOPSCurrentCapacityKey] as? Int else { continue }
            let ac = info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            if percent != capacity { percent = capacity }
            if onAC != ac { onAC = ac }
            return
        }
    }
}

/// Output volume of the default device, pushed by CoreAudio.
@MainActor
@Observable
final class Volume {
    static let shared = Volume()
    /// 0...100; 0 while muted.
    private(set) var percent = 0

    private var device = AudioDeviceID(kAudioObjectUnknown)
    private let virtualMainVolume: AudioObjectPropertySelector = 0x766D_7663 // 'vmvc'

    private init() {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            Task { @MainActor in self?.attach() }
        }
        attach()
    }

    /// Follow the current default output device.
    private func attach() {
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        if id != device {
            device = id
            for selector in [virtualMainVolume, kAudioDevicePropertyMute] {
                var address = self.address(selector, kAudioDevicePropertyScopeOutput)
                AudioObjectAddPropertyListenerBlock(id, &address, .main) { [weak self] _, _ in
                    Task { @MainActor in self?.update() }
                }
            }
        }
        update()
    }

    private func update() {
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = address(virtualMainVolume, kAudioDevicePropertyScopeOutput)
        AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume)

        var muted = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        address = self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted)

        let next = muted != 0 ? 0 : Int((volume * 100).rounded())
        if percent != next { percent = next }
    }

    private func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope)
        -> AudioObjectPropertyAddress
    {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}

/// CPU and memory use, sampled from the kernel (no `top`, no `vm_stat`).
@MainActor
@Observable
final class SystemStats {
    static let shared = SystemStats()
    private(set) var cpu = 0
    private(set) var memory = 0

    private var lastTicks: (used: UInt64, total: UInt64)?

    private init() {
        every(3) { [weak self] in self?.update() }
    }

    private func update() {
        if let ticks = cpuTicks() {
            if let last = lastTicks, ticks.total > last.total {
                let next = Int((Double(ticks.used - last.used) / Double(ticks.total - last.total) * 100).rounded())
                if cpu != next { cpu = next }
            }
            lastTicks = ticks
        }
        if let next = memoryPercent(), memory != next { memory = next }
    }

    private func cpuTicks() -> (used: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        let used = UInt64(user) + UInt64(system) + UInt64(nice)
        return (used, used + UInt64(idle))
    }

    /// Memory Used as Activity Monitor shows it: app memory + wired + compressed.
    private func memoryPercent() -> Int? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = UInt64(stats.internal_page_count) - UInt64(stats.purgeable_count)
            + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        let used = Double(pages) * Double(vm_kernel_page_size)
        return Int((used / Double(ProcessInfo.processInfo.physicalMemory) * 100).rounded())
    }
}

/// Whether Wi-Fi carries a connection, pushed by the network path monitor.
@MainActor
@Observable
final class WiFi {
    static let shared = WiFi()
    private(set) var connected = false
    private let monitor = NWPathMonitor(requiredInterfaceType: .wifi)

    private init() {
        monitor.pathUpdateHandler = { path in
            let connected = path.status == .satisfied
            Task { @MainActor in WiFi.shared.connected = connected }
        }
        monitor.start(queue: .global(qos: .utility))
    }
}

/// The selected keyboard layout, pushed on every switch.
@MainActor
@Observable
final class Keyboard {
    static let shared = Keyboard()
    /// What the system's input menu shows in its badge: "A" for ABC, else
    /// the layout's language ("HU", "DE").
    private(set) var badge = "?"

    private init() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        update()
    }

    /// Switch to the next enabled keyboard layout.
    func selectNext() {
        let filter = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable: true,
        ] as CFDictionary
        guard let sources = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource],
              !sources.isEmpty else { return }
        let current = string(TISCopyCurrentKeyboardInputSource().takeRetainedValue(), kTISPropertyInputSourceID)
        let index = sources.firstIndex { string($0, kTISPropertyInputSourceID) == current } ?? -1
        TISSelectInputSource(sources[(index + 1) % sources.count])
    }

    private func update() {
        let source = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        let id = string(source, kTISPropertyInputSourceID) ?? ""
        var next = "?"
        if id.hasSuffix(".ABC") {
            next = "A"
        } else if let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages),
                  let language = (Unmanaged<CFArray>.fromOpaque(pointer).takeUnretainedValue() as? [String])?.first {
            next = String(language.prefix(2)).uppercased()
        }
        if badge != next { badge = next }
    }

    private func string(_ source: TISInputSource, _ key: CFString) -> String? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }
}

/// Tailscale, Docker, caffeinate and Keep Awake: the four lights of the status pill.
@MainActor
@Observable
final class Services {
    static let shared = Services()
    private(set) var tailscale = false
    private(set) var tailscalePeers = 0
    private(set) var docker = false
    private(set) var caffeinate = false
    private(set) var keepAwake = false

    private init() {
        every(30) { [weak self] in await self?.updateTailscale() }
        every(10) { [weak self] in await self?.updateDocker() }
        every(5) { [weak self] in self?.updatePower() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updatePower()
                await self?.updateDocker()
                await self?.updateTailscale()
            }
        }
    }

    private func updateTailscale() async {
        var running = false
        var peers = 0
        if let data = await Shell.run(Config.tailscale, ["status", "--json"])?.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            running = json["BackendState"] as? String == "Running"
            peers = (json["Peer"] as? [String: [String: Any]] ?? [:]).values
                .filter { $0["Active"] as? Bool == true }.count
        }
        if tailscale != running { tailscale = running }
        if tailscalePeers != peers { tailscalePeers = peers }
    }

    private func updateDocker() async {
        let engine = await Task.detached(priority: .utility) { Self.dockerAnswers() }.value
        if docker != engine { docker = engine }
    }

    /// Whether the Docker engine answers a ping on its socket.
    private nonisolated static func dockerAnswers() -> Bool {
        let connection = socket(AF_UNIX, SOCK_STREAM, 0)
        guard connection >= 0 else { return false }
        defer { close(connection) }
        // An engine that is slow counts as off, and must not hold the bar up.
        var limit = timeval(tv_sec: 2, tv_usec: 0)
        var on: Int32 = 1
        setsockopt(connection, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(connection, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let fits = withUnsafeMutableBytes(of: &address.sun_path) { path in
            Config.dockerSocket.utf8.count < path.count && { path.copyBytes(from: Config.dockerSocket.utf8); return true }()
        }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(connection, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard fits, connected == 0 else { return false }
        let request = Array("GET /_ping HTTP/1.0\r\nHost: localhost\r\n\r\n".utf8)
        guard send(connection, request, request.count, 0) == request.count else { return false }
        // "HTTP/1.0 200 OK": the status is all that matters.
        var answer = [UInt8](repeating: 0, count: 64)
        let count = recv(connection, &answer, answer.count, 0)
        return count > 0 && String(decoding: answer.prefix(count), as: UTF8.self)
            .split(separator: " ").dropFirst().first == "200"
    }

    /// Keep Awake and caffeinate, from the system's list of what holds the
    /// Mac awake.
    private func updatePower() {
        var awake = false
        var active = false
        var reference: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&reference) == kIOReturnSuccess,
              let processes = reference?.takeRetainedValue() as NSDictionary? else { return }
        for (key, value) in processes {
            guard let pid = (key as? NSNumber)?.int32Value, let assertions = value as? [[String: Any]] else { continue }
            if assertions.contains(where: { ($0["AssertName"] as? String)?.contains(Config.keepAwakeAssertion) == true }) {
                awake = true
            }
            // Claude Code runs its own short `caffeinate` while working, so
            // a caffeinate whose parent is claude does not count.
            if !active, Self.name(of: pid) == "caffeinate" { active = Self.name(of: Self.parent(of: pid)) != "claude" }
        }
        if keepAwake != awake { keepAwake = awake }
        if caffeinate != active { caffeinate = active }
    }

    private static func name(of pid: pid_t) -> String {
        var name = [CChar](repeating: 0, count: 256)
        proc_name(pid, &name, UInt32(name.count))
        return String(cString: name)
    }

    private static func parent(of pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
        return pid_t(info.pbi_ppid)
    }
}
