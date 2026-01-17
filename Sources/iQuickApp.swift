import SwiftUI
import Cocoa
import CoreAudio
import AudioToolbox
import ServiceManagement

// MARK: - Configuration Model
class Configuration: ObservableObject, @unchecked Sendable {
    @Published var scrollMultiplier: Double { willSet { save(newValue, for: "scrollMultiplier") } }
    @Published var volumeStep: Float { willSet { save(newValue, for: "volumeStep") } }
    @Published var invertScroll: Bool { willSet { save(newValue, for: "invertScroll") } }
    
    init() {
        let defaults = UserDefaults.standard
        self.scrollMultiplier = defaults.object(forKey: "scrollMultiplier") as? Double ?? 20.0
        self.volumeStep = defaults.object(forKey: "volumeStep") as? Float ?? (1.0 / 16.0)
        self.invertScroll = defaults.bool(forKey: "invertScroll")
    }
    
    private func save<T>(_ value: T, for key: String) {
        UserDefaults.standard.set(value, forKey: key)
        #if DEBUG
        Task { await FileLogger.shared.log("Saved setting '\(key)' = \(value)") }
        #endif
    }
}

// MARK: - Data Models & Action Executor
private let iQuickEventTag: Int64 = 12345
enum ScreenRegion { case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight, none }
enum Action {
    case volumeUp, volumeDown, acceleratedScroll
    case custom(keyCode: CGKeyCode, modifiers: CGEventFlags)
}

struct ActionExecutor {
    static func execute(_ action: Action, originalEvent: CGEvent, scrollMultiplier: Double, volumeStep: Float) -> Unmanaged<CGEvent>? {
        switch action {
        case .volumeUp:
            SystemVolume.increase(by: volumeStep)
            return Unmanaged.passUnretained(originalEvent)
        case .volumeDown:
            SystemVolume.decrease(by: volumeStep)
            return Unmanaged.passUnretained(originalEvent)
        case .acceleratedScroll:
            return amplifyScroll(event: originalEvent, scrollMultiplier: scrollMultiplier)
        case .custom(let keyCode, let modifiers):
            postCustomKeyEvent(keyCode: keyCode, modifiers: modifiers)
            return Unmanaged.passUnretained(originalEvent)
        }
    }

    private static func postCustomKeyEvent(keyCode: CGKeyCode, modifiers: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState); let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true); keyDown?.flags = modifiers; keyDown?.setIntegerValueField(.eventSourceUserData, value: iQuickEventTag); let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false); keyUp?.flags = modifiers; keyUp?.setIntegerValueField(.eventSourceUserData, value: iQuickEventTag); keyDown?.post(tap: .cgSessionEventTap); keyUp?.post(tap: .cgSessionEventTap)
        #if DEBUG
        Task { await FileLogger.shared.log("Executed custom key press, code: \(keyCode), modifiers: \(modifiers.rawValue)") }
        #endif
    }

    private static func amplifyScroll(event: CGEvent, scrollMultiplier: Double) -> Unmanaged<CGEvent>? {
        let multiplier = Int64(scrollMultiplier)
        let originalDelta = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        guard let amplifiedEvent = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(originalDelta * multiplier), wheel2: 0, wheel3: 0) else { return Unmanaged.passUnretained(event) }
        amplifiedEvent.setIntegerValueField(.scrollWheelEventIsContinuous, value: event.getIntegerValueField(.scrollWheelEventIsContinuous)); amplifiedEvent.flags = event.flags; amplifiedEvent.setIntegerValueField(.eventSourceUserData, value: iQuickEventTag); amplifiedEvent.post(tap: .cgSessionEventTap)
        #if DEBUG
        Task { await FileLogger.shared.log("Amplified scroll by \(multiplier)x") }
        #endif
        return nil
    }
}

// MARK: - Global Event Callback
func eventTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let appDelegate = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()

    let currentScrollMultiplier = appDelegate.config.scrollMultiplier
    let currentVolumeStep = appDelegate.config.volumeStep
    let currentInvertScroll = appDelegate.config.invertScroll
    
    if event.getIntegerValueField(.eventSourceUserData) == iQuickEventTag { return Unmanaged.passUnretained(event) }
    guard type == .scrollWheel else { return Unmanaged.passUnretained(event) }
    
    let location = event.location; let scrollDelta = event.getIntegerValueField(.scrollWheelEventDeltaAxis1); guard scrollDelta != 0 else { return Unmanaged.passUnretained(event) }
    
    var currentRegion: ScreenRegion = .none; let tolerance: CGFloat = 10.0
    for screen in NSScreen.screens {
        if screen.frame.contains(location) {
            let localY = location.y - screen.frame.origin.y; let localX = location.x - screen.frame.origin.x
            let isTop = localY < tolerance; let isBottom = localY > screen.frame.height - tolerance; let isLeft = localX < tolerance; let isRight = localX > screen.frame.width - tolerance
            if isTop && isLeft { currentRegion = .topLeft; break }; if isTop && isRight { currentRegion = .topRight; break }; if isBottom && isLeft { currentRegion = .bottomLeft; break }; if isBottom && isRight { currentRegion = .bottomRight; break }; if isTop { currentRegion = .top; break }; if isRight { currentRegion = .right; break }; if isBottom { currentRegion = .bottom; break }; if isLeft { currentRegion = .left; break }
        }
    }
    
    if currentRegion != .none {
        #if DEBUG
        Task { await FileLogger.shared.log("Scroll detected in region: \(currentRegion)") }
        #endif

        switch currentRegion {
        case .topLeft:
            // Apply scroll inversion only for volume control
            var scrollUp = scrollDelta < 0
            if currentInvertScroll { scrollUp.toggle() }
            return ActionExecutor.execute(scrollUp ? .volumeUp : .volumeDown, originalEvent: event, scrollMultiplier: currentScrollMultiplier, volumeStep: currentVolumeStep)
        case .top:
            // Don't apply scroll inversion for custom shortcuts
            let scrollUp = scrollDelta < 0
            let action = scrollUp ? Action.custom(keyCode: 37, modifiers: [.maskControl, .maskShift]) : Action.custom(keyCode: 4, modifiers: [.maskControl, .maskShift])
            return ActionExecutor.execute(action, originalEvent: event, scrollMultiplier: currentScrollMultiplier, volumeStep: currentVolumeStep)
        case .left, .right:
            return ActionExecutor.execute(.acceleratedScroll, originalEvent: event, scrollMultiplier: currentScrollMultiplier, volumeStep: currentVolumeStep)
        default: break
        }
    }
    return Unmanaged.passUnretained(event)
}

// MARK: - App & Delegate
@main struct iQuickApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    var body: some Scene { WindowGroup { ContentView().environmentObject(appDelegate.config) }.windowStyle(.hiddenTitleBar) }
}
@MainActor class AppDelegate: NSObject, NSApplicationDelegate {
    let config = Configuration()
    @Published var hasAccessibilityPermission = false
    private var eventTap: CFMachPort?
    static private(set) var instance: AppDelegate!; var statusItem: NSStatusItem!; var window: NSWindow?
    private var volumeHUDWindow: NSWindow?
    private var volumeHUDTimer: Timer?
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        Task { await FileLogger.shared.setup() }
        #endif
        AppDelegate.instance = self; NSApp.setActivationPolicy(.accessory); self.window = NSApp.windows.first; self.window?.close(); statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); if let button = statusItem.button { button.image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "iQuick App Icon") }; let menu = NSMenu(); menu.addItem(withTitle: "Settings...", action: #selector(openSettings), keyEquivalent: ","); menu.addItem(NSMenuItem.separator()); let launchAtLoginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: ""); launchAtLoginItem.state = isLaunchAtLoginEnabled() ? .on : .off; menu.addItem(launchAtLoginItem); menu.addItem(NSMenuItem.separator()); menu.addItem(withTitle: "Quit iQuick", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); statusItem.menu = menu; setupAndCheckPermissions()
    }
    @objc func toggleLaunchAtLogin() {
        let isEnabled = isLaunchAtLoginEnabled()
        setLaunchAtLogin(enabled: !isEnabled)
        if let menu = statusItem.menu {
            let launchAtLoginItem = menu.items.first { $0.action == #selector(toggleLaunchAtLogin) }
            launchAtLoginItem?.state = !isEnabled ? .on : .off
        }
    }

    private func isLaunchAtLoginEnabled() -> Bool {
        let appBundlePath = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = [
            "-e",
            "tell application \"System Events\" to get the name of every login item",
            "-e",
            "tell application \"System Events\" to get the path of every login item"
        ]

        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe

        do {
            try task.run()
            task.waitUntilExit()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                return output.contains(appBundlePath)
            }
        } catch {
            return false
        }

        return false
    }

    private func setLaunchAtLogin(enabled: Bool) {
        let appBundlePath = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")

        if enabled {
            task.arguments = [
                "-e",
                "tell application \"System Events\" to make login item at end with properties {path:\"\(appBundlePath)\", hidden:false}"
            ]
        } else {
            task.arguments = [
                "-e",
                "tell application \"System Events\" to delete every login item whose path is \"\(appBundlePath)\""
            ]
        }

        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            #if DEBUG
            print("Failed to set launch at login: \(error)")
            #endif
        }
    }

    func setupAndCheckPermissions() {
        let hasPermission = AXIsProcessTrusted()
        self.hasAccessibilityPermission = hasPermission
        if hasPermission {
            if eventTap == nil {
                #if DEBUG
                Task { await FileLogger.shared.log("Permissions granted. Setting up event tap.") }
                #endif
                setupEventTap()
            }
        } else {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: false)
                eventTap = nil
                #if DEBUG
                Task { await FileLogger.shared.log("Permissions revoked. Event tap disabled.") }
                #endif
            }
        }
    }

    func setupEventTap() {
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let eventMask = (1 << CGEventType.scrollWheel.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: CGEventMask(eventMask), callback: eventTapCallback, userInfo: selfPtr) else {
            #if DEBUG
            Task { await FileLogger.shared.log("Failed to create event tap") }
            #endif
            return
        }
        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.eventTap = tap
        #if DEBUG
        Task { await FileLogger.shared.log("Event tap created and enabled for scroll wheel.") }
        #endif
    }
    @objc func openSettings() { setupAndCheckPermissions(); if let window = self.window { window.styleMask = [.titled, .closable]; window.setContentSize(NSSize(width: 420, height: 400)); window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) } }

    func showVolumeHUD(volume: Float) {
        // Cancel existing timer
        volumeHUDTimer?.invalidate()
        volumeHUDTimer = nil

        // Create or update volume HUD window
        if volumeHUDWindow == nil {
            let hudView = VolumeHUDView(volume: volume)
            let hostingController = NSHostingController(rootView: hudView)

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.contentViewController = hostingController
            window.backgroundColor = .clear
            window.isOpaque = false
            window.level = .floating
            window.ignoresMouseEvents = true

            // Center the window on the screen
            if let screen = NSScreen.main {
                let screenFrame = screen.visibleFrame
                window.setFrameOrigin(NSPoint(
                    x: screenFrame.midX - window.frame.width / 2,
                    y: screenFrame.midY - window.frame.height / 2
                ))
            }

            volumeHUDWindow = window
            window.orderFront(nil)
        } else {
            // Update existing window
            if let hostingController = volumeHUDWindow?.contentViewController as? NSHostingController<VolumeHUDView> {
                hostingController.rootView = VolumeHUDView(volume: volume)
            }
            volumeHUDWindow?.orderFront(nil)
        }

        // Hide the window after 2 seconds
        volumeHUDTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.hideVolumeHUD()
            }
        }
    }

    private func hideVolumeHUD() {
        volumeHUDWindow?.orderOut(nil)
        volumeHUDTimer?.invalidate()
        volumeHUDTimer = nil
    }
}

// MARK: - SwiftUI Views
struct VolumeHUDView: View {
    let volume: Float
    @State private var showAnimation = false

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 40))
                .foregroundColor(.white)

            HStack(spacing: 4) {
                ForEach(0..<16, id: \.self) { index in
                    Rectangle()
                        .fill(index < Int(volume * 16) ? Color.white : Color.white.opacity(0.3))
                        .frame(width: 6, height: CGFloat(8 + index * 2))
                        .cornerRadius(3)
                        .scaleEffect(showAnimation ? 1.0 : 0.8)
                        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: showAnimation)
                }
            }
            .frame(height: 40)

            Text("\(Int(volume * 100))%")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.black.opacity(0.8))
                .shadow(color: .black.opacity(0.3), radius: 20, x: 0, y: 10)
        )
        .onAppear {
            withAnimation(.easeOut(duration: 0.2)) {
                showAnimation = true
            }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var config: Configuration
    private let iconSize: CGFloat = 28

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(.accentColor)
                Text("iQuick")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 20)

            Divider()

            VStack(spacing: 20) {
                    // Scroll Multiplier Section
                    SettingSection(icon: "arrow.up.arrow.down.circle.fill", iconColor: .blue) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Scroll Multiplier")
                                    .font(.system(size: 14, weight: .medium))
                                Spacer()
                                Text("\(Int(config.scrollMultiplier))x")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.accentColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.accentColor.opacity(0.1))
                                    .cornerRadius(6)
                            }
                            Slider(value: $config.scrollMultiplier, in: 2...30, step: 1)
                                .accentColor(.accentColor)
                            Text("Amplify scrolling speed on screen edges")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }

                    // Volume Step Section
                    SettingSection(icon: "speaker.wave.3.fill", iconColor: .green) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Volume Step")
                                    .font(.system(size: 14, weight: .medium))
                                Spacer()
                                Text("\(Int(config.volumeStep * 100))%")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.accentColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.accentColor.opacity(0.1))
                                    .cornerRadius(6)
                            }
                            Slider(value: $config.volumeStep, in: 0.01...0.25)
                                .accentColor(.accentColor)
                            Text("Adjust volume change amount per scroll")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }

                    // Invert Scroll Toggle
                    SettingSection(icon: "arrow.triangle.2.circlepath", iconColor: .orange) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Invert Scroll for Volume")
                                    .font(.system(size: 14, weight: .medium))
                                Text("Reverse scroll direction for volume control only")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: $config.invertScroll)
                                .toggleStyle(SwitchToggleStyle(tint: .accentColor))
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 24)

            Divider()

            // Footer
            HStack {
                Text("Settings auto-saved")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
                Text("v1.0")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .frame(width: 420, height: 400)
        .background(Color(NSColor.windowBackgroundColor))
    }
}

struct SettingSection<Content: View>: View {
    let icon: String
    let iconColor: Color
    let content: () -> Content

    init(icon: String, iconColor: Color, @ViewBuilder content: @escaping () -> Content) {
        self.icon = icon
        self.iconColor = iconColor
        self.content = content
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundColor(iconColor)
                .frame(width: 28, height: 28)
                .background(iconColor.opacity(0.15))
                .cornerRadius(8)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
        }
        .padding(16)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
}

// MARK: - Helper code
actor FileLogger {
    static let shared = FileLogger()

    private var logFileHandle: FileHandle?
    private let logsDirectory: URL
    private let logFilePath: URL

    private init() {
        let appSupportDirectory = try! FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        self.logsDirectory = appSupportDirectory.appendingPathComponent("iQuick").appendingPathComponent("Logs")
        self.logFilePath = logsDirectory.appendingPathComponent("iQuickDebug.log")
    }

    func setup() {
        do {
            if !FileManager.default.fileExists(atPath: logsDirectory.path) {
                try FileManager.default.createDirectory(at: logsDirectory, withIntermediateDirectories: true, attributes: nil)
            }
            if !FileManager.default.fileExists(atPath: logFilePath.path) {
                FileManager.default.createFile(atPath: logFilePath.path, contents: nil, attributes: nil)
            }
            self.logFileHandle = try FileHandle(forWritingTo: logFilePath)
            self.logFileHandle?.seekToEndOfFile()
            log("--- iQuick Session Started: \(Date()) ---")
        } catch {
            print("Error setting up file logger: \(error)")
        }
    }

    func log(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .medium)
        let logMessage = "[\(timestamp)] \(message)\n"
        if let data = logMessage.data(using: .utf8) {
            logFileHandle?.write(data)
            logFileHandle?.synchronizeFile()
        } else {
            print("Error: Could not convert log message to data: \(message)")
        }
    }
}

enum SystemVolume {
    static func increase(by increment: Float) { if let current = get() { let newVolume = min(1.0, current + increment); set(newVolume); showVolumeOSD(volume: newVolume) } }
    static func decrease(by decrement: Float) { if let current = get() { let newVolume = max(0.0, current - decrement); set(newVolume); showVolumeOSD(volume: newVolume) } }
    static func set(_ volume: Float) {
        guard (0...1).contains(volume) else {
            #if DEBUG
            Task { await FileLogger.shared.log("⚠️ Volume value must be between 0.0 and 1.0") }
            #endif
            return
        }
        guard let deviceID = getDefaultOutputDevice() else { return }
        var propertyAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var newVolume = Float32(volume)
        let size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectSetPropertyData(deviceID, &propertyAddress, 0, nil, size, &newVolume)
        if status != noErr {
            #if DEBUG
            Task { await FileLogger.shared.log("❌ Failed to set volume, error code: \(status)") }
            #endif
        } else {
            #if DEBUG
            Task { await FileLogger.shared.log("✅ Set volume to \(volume)") }
            #endif
        }
    }
    static func get() -> Float? { guard let deviceID = getDefaultOutputDevice() else { return nil }; var volume: Float32 = 0; var propertyAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain); var size = UInt32(MemoryLayout<Float32>.size); let status = AudioObjectGetPropertyData(deviceID, &propertyAddress, 0, nil, &size, &volume); return status == noErr ? Float(volume) : nil }
    private static func getDefaultOutputDevice() -> AudioObjectID? { var deviceID: AudioObjectID = 0; var propertyAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain); var size = UInt32(MemoryLayout<AudioObjectID>.size); let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, &size, &deviceID); return status == noErr ? deviceID : nil }

    private static func showVolumeOSD(volume: Float) {
        DispatchQueue.main.async {
            if let appDelegate = AppDelegate.instance {
                appDelegate.showVolumeHUD(volume: volume)
            }
        }
    }
}
