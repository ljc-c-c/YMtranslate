//
//  MouseRecognitionInspector.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import CoreGraphics
import Foundation
import IOKit
import IOKit.hid

// MARK: - MouseHardwareInfo

struct MouseHardwareInfo: Identifiable, Hashable {
    let id: String
    let productName: String
    let manufacturer: String
    let transport: String
    let productID: Int?
    let vendorID: Int?
    let isBuiltIn: Bool

    var formattedProductID: String {
        guard let productID else {
            return String(localized: "mouse.recognition.unknown")
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: productID)) ?? "\(productID)"
    }

    var formattedHexIDs: String? {
        guard vendorID != nil || productID != nil else { return nil }
        let vendor = vendorID.map { String(format: "0x%04X", $0) } ?? "--"
        let product = productID.map { String(format: "0x%04X", $0) } ?? "--"
        return "VID \(vendor) · PID \(product)"
    }
}

// MARK: - MouseButtonEventRecord

struct MouseButtonEventRecord: Identifiable {
    enum Phase: Equatable {
        case down
        case up
        case triggered

        // MARK: Internal

        var localizedLabel: String {
            switch self {
            case .down:
                String(localized: "mouse.recognition.phase.down")
            case .up:
                String(localized: "mouse.recognition.phase.up")
            case .triggered:
                String(localized: "mouse.recognition.phase.triggered")
            }
        }
    }

    enum EventSource: String {
        case cgEventTap = "CGEventTap"
        case nsEvent = "NSEvent"
    }

    let id = UUID()
    let timestamp: Date
    let buttonNumber: Int
    let phase: Phase
    let eventTypeName: String
    let modifiers: [String]
    let clickCount: Int
    let source: EventSource
    let extraDetail: String?

    var buttonName: String {
        switch buttonNumber {
        case 0:
            String(localized: "mouse.recognition.button.left")
        case 1:
            String(localized: "mouse.recognition.button.right")
        case 2:
            String(localized: "mouse.recognition.button.middle")
        case 3:
            String(localized: "mouse.recognition.button.side_back")
        case 4:
            String(localized: "mouse.recognition.button.side_forward")
        case -10:
            String(localized: "mouse.recognition.button.wheel_left")
        case -11:
            String(localized: "mouse.recognition.button.wheel_right")
        default:
            String(localized: "mouse.recognition.button.side \(buttonNumber - 2)")
        }
    }

    var displayTitle: String {
        let prefix = modifiers.isEmpty ? "" : modifiers.joined(separator: " ") + " + "
        if phase == .triggered {
            return "\(prefix)\(buttonName)"
        }
        return "\(prefix)\(buttonName)\(phase.localizedLabel)"
    }

    var technicalSummary: String {
        var parts: [String] = []
        if buttonNumber >= 0 {
            parts.append("buttonNumber: \(buttonNumber)")
        }
        parts.append(eventTypeName)
        if clickCount > 1, phase == .down {
            parts.append("clickCount: \(clickCount)")
        }
        if let extraDetail, !extraDetail.isEmpty {
            parts.append(extraDetail)
        }
        parts.append(source.rawValue)
        return parts.joined(separator: " · ")
    }
}

// MARK: - MouseRecognitionInspector

/// Reads connected mouse hardware metadata via IOKit IORegistry (without triggering
/// Input Monitoring prompts) and listens for live mouse button events via CGEventTap
/// with an NSEvent fallback.
final class MouseRecognitionInspector: ObservableObject {
    // MARK: Lifecycle

    deinit {
        stop()
    }

    // MARK: Internal

    enum CaptureMode: Equatable {
        case idle
        case cgEventTap
        case nsEventFallback
    }

    @Published var devices: [MouseHardwareInfo] = []
    @Published var selectedDeviceID: String?
    @Published var latestEvent: MouseButtonEventRecord?
    @Published var recentEvents: [MouseButtonEventRecord] = []
    @Published var activePressedButtons: Set<Int> = []
    @Published var seenButtonNumbers: Set<Int> = []
    @Published var captureMode: CaptureMode = .idle
    @Published var isAccessibilityTrusted: Bool = AXIsProcessTrusted()

    var selectedDevice: MouseHardwareInfo? {
        if let selectedDeviceID, let matched = devices.first(where: { $0.id == selectedDeviceID }) {
            return matched
        }
        return devices.first
    }

    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        stop()

        isAccessibilityTrusted = AXIsProcessTrusted()
        refreshDevices()

        if startCGEventTap() {
            captureMode = .cgEventTap
        } else {
            startNSEventFallback()
            captureMode = .nsEventFallback
        }
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))

        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            if let runLoopSource, let installedRunLoop {
                CFRunLoopRemoveSource(installedRunLoop, runLoopSource, .commonModes)
            }
            CFMachPortInvalidate(eventTap)
            self.eventTap = nil
            runLoopSource = nil
            installedRunLoop = nil
        }

        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }

        activePressedButtons.removeAll()
        captureMode = .idle
    }

    func clearHistory() {
        latestEvent = nil
        recentEvents.removeAll()
        activePressedButtons.removeAll()
        seenButtonNumbers.removeAll()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshDevices() {
        isAccessibilityTrusted = AXIsProcessTrusted()
        let scanned = scanConnectedMouseDevices()
        devices = scanned

        if let currentID = selectedDeviceID, scanned.contains(where: { $0.id == currentID }) {
            return
        }
        selectedDeviceID = scanned.first?.id
    }

    // MARK: Private

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var installedRunLoop: CFRunLoop?
    private var localMonitor: Any?
    private var globalMonitor: Any?

    private let maxRecentEvents = 12

    // MARK: - Event Capture

    private func startCGEventTap() -> Bool {
        let monitoredTypes: [CGEventType] = [
            .leftMouseDown,
            .leftMouseUp,
            .rightMouseDown,
            .rightMouseUp,
            .otherMouseDown,
            .otherMouseUp,
            .scrollWheel,
        ]
        let eventMask = monitoredTypes.reduce(CGEventMask(0)) { partial, type in
            partial | (CGEventMask(1) << type.rawValue)
        }

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let inspector = Unmanaged<MouseRecognitionInspector>.fromOpaque(refcon).takeUnretainedValue()

            switch type {
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                if let tap = inspector.eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
            default:
                if let record = inspector.makeRecord(from: event, type: type) {
                    DispatchQueue.main.async { [weak inspector] in
                        inspector?.recordEvent(record)
                    }
                }
            }
            return Unmanaged.passUnretained(event)
        }

        let refcon = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: refcon
        ) else {
            return false
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        let mainLoop = CFRunLoopGetMain()
        installedRunLoop = mainLoop
        CFRunLoopAddSource(mainLoop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func startNSEventFallback() {
        let mask: NSEvent.EventTypeMask = [
            .leftMouseDown,
            .leftMouseUp,
            .rightMouseDown,
            .rightMouseUp,
            .otherMouseDown,
            .otherMouseUp,
        ]

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            if let record = self?.makeRecord(from: event) {
                DispatchQueue.main.async {
                    self?.recordEvent(record)
                }
            }
            return event
        }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            if let record = self?.makeRecord(from: event) {
                DispatchQueue.main.async {
                    self?.recordEvent(record)
                }
            }
        }
    }

    private func makeRecord(from event: CGEvent, type: CGEventType) -> MouseButtonEventRecord? {
        let modifiers = modifierSymbols(from: event.flags)
        let clickCount = Int(event.getIntegerValueField(.mouseEventClickState))

        switch type {
        case .leftMouseDown:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 0,
                phase: .down,
                eventTypeName: "leftMouseDown",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .cgEventTap,
                extraDetail: nil
            )
        case .leftMouseUp:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 0,
                phase: .up,
                eventTypeName: "leftMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .cgEventTap,
                extraDetail: nil
            )
        case .rightMouseDown:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 1,
                phase: .down,
                eventTypeName: "rightMouseDown",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .cgEventTap,
                extraDetail: nil
            )
        case .rightMouseUp:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 1,
                phase: .up,
                eventTypeName: "rightMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .cgEventTap,
                extraDetail: nil
            )
        case .otherMouseDown:
            let buttonNumber = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: buttonNumber,
                phase: .down,
                eventTypeName: "otherMouseDown",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .cgEventTap,
                extraDetail: nil
            )
        case .otherMouseUp:
            let buttonNumber = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: buttonNumber,
                phase: .up,
                eventTypeName: "otherMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .cgEventTap,
                extraDetail: nil
            )
        case .scrollWheel:
            // Only capture discrete horizontal wheel clicks (tilt wheel left/right)
            // so ordinary vertical scrolling or trackpad gestures do not spam.
            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            let deltaAxis2 = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
            guard !isContinuous, deltaAxis2 != 0 else { return nil }
            let buttonNumber = deltaAxis2 > 0 ? -10 : -11
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: buttonNumber,
                phase: .triggered,
                eventTypeName: "scrollWheel",
                modifiers: modifiers,
                clickCount: 0,
                source: .cgEventTap,
                extraDetail: "axis2: \(deltaAxis2 > 0 ? "+\(deltaAxis2)" : "\(deltaAxis2)")"
            )
        default:
            return nil
        }
    }

    private func makeRecord(from event: NSEvent) -> MouseButtonEventRecord? {
        let modifiers = modifierSymbols(from: event.modifierFlags)
        let clickCount = event.clickCount

        switch event.type {
        case .leftMouseDown:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 0,
                phase: .down,
                eventTypeName: "leftMouseDown",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent,
                extraDetail: nil
            )
        case .leftMouseUp:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 0,
                phase: .up,
                eventTypeName: "leftMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent,
                extraDetail: nil
            )
        case .rightMouseDown:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 1,
                phase: .down,
                eventTypeName: "rightMouseDown",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent,
                extraDetail: nil
            )
        case .rightMouseUp:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 1,
                phase: .up,
                eventTypeName: "rightMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent,
                extraDetail: nil
            )
        case .otherMouseDown:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: event.buttonNumber,
                phase: .down,
                eventTypeName: "otherMouseDown",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent,
                extraDetail: nil
            )
        case .otherMouseUp:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: event.buttonNumber,
                phase: .up,
                eventTypeName: "otherMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent,
                extraDetail: nil
            )
        default:
            return nil
        }
    }

    private func recordEvent(_ record: MouseButtonEventRecord) {
        latestEvent = record
        seenButtonNumbers.insert(record.buttonNumber)
        switch record.phase {
        case .down:
            activePressedButtons.insert(record.buttonNumber)
        case .up:
            activePressedButtons.remove(record.buttonNumber)
        case .triggered:
            break
        }

        recentEvents.insert(record, at: 0)
        if recentEvents.count > maxRecentEvents {
            recentEvents.removeLast(recentEvents.count - maxRecentEvents)
        }
    }

    private func modifierSymbols(from flags: CGEventFlags) -> [String] {
        var result: [String] = []
        if flags.contains(.maskControl) { result.append("⌃") }
        if flags.contains(.maskAlternate) { result.append("⌥") }
        if flags.contains(.maskShift) { result.append("⇧") }
        if flags.contains(.maskCommand) { result.append("⌘") }
        return result
    }

    private func modifierSymbols(from flags: NSEvent.ModifierFlags) -> [String] {
        var result: [String] = []
        if flags.contains(.control) { result.append("⌃") }
        if flags.contains(.option) { result.append("⌥") }
        if flags.contains(.shift) { result.append("⇧") }
        if flags.contains(.command) { result.append("⌘") }
        return result
    }

    // MARK: - IORegistry Mouse Discovery

    private func scanConnectedMouseDevices() -> [MouseHardwareInfo] {
        guard let matching = IOServiceMatching("IOHIDDevice") else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var results: [MouseHardwareInfo] = []
        var seenIDs: Set<String> = []
        let unknownText = String(localized: "mouse.recognition.unknown")

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }

            guard isMouseOrPointerHIDDevice(service) else { continue }

            let product = (readStringProperty(kIOHIDProductKey, from: service) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let vendorID = readIntProperty(kIOHIDVendorIDKey, from: service)
            let productID = readIntProperty(kIOHIDProductIDKey, from: service)
            let transport = (readStringProperty(kIOHIDTransportKey, from: service) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rawManufacturer = (readStringProperty(kIOHIDManufacturerKey, from: service) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let builtInFlag = readBoolProperty(kIOHIDBuiltInKey, from: service) ?? false

            // Skip unnamed internal virtual HID entries.
            if product.isEmpty, vendorID == nil, productID == nil {
                continue
            }

            let isBuiltIn = builtInFlag
                || transport.caseInsensitiveCompare("SPI") == .orderedSame
                || product.localizedCaseInsensitiveContains("Apple Internal")

            let manufacturer = rawManufacturer.isEmpty
                ? (knownManufacturerName(forVendorID: vendorID) ?? unknownText)
                : rawManufacturer

            let displayProduct = product.isEmpty ? unknownText : product
            let displayTransport = transport.isEmpty ? unknownText : transport

            let dedupeID = "\(displayProduct)|\(vendorID ?? -1)|\(productID ?? -1)|\(displayTransport)"
            guard seenIDs.insert(dedupeID).inserted else { continue }

            results.append(
                MouseHardwareInfo(
                    id: dedupeID,
                    productName: displayProduct,
                    manufacturer: manufacturer,
                    transport: displayTransport,
                    productID: productID,
                    vendorID: vendorID,
                    isBuiltIn: isBuiltIn
                )
            )
        }

        // Prioritize external mice (Bluetooth / USB / Wireless) over built-in trackpads.
        results.sort { lhs, rhs in
            if lhs.isBuiltIn != rhs.isBuiltIn {
                return !lhs.isBuiltIn
            }
            let lhsIsTrackpad = lhs.productName.localizedCaseInsensitiveContains("Trackpad")
            let rhsIsTrackpad = rhs.productName.localizedCaseInsensitiveContains("Trackpad")
            if lhsIsTrackpad != rhsIsTrackpad {
                return !lhsIsTrackpad
            }
            return lhs.productName.localizedCaseInsensitiveCompare(rhs.productName) == .orderedAscending
        }

        return results
    }

    private func isMouseOrPointerHIDDevice(_ service: io_registry_entry_t) -> Bool {
        let genericDesktopPage = Int(kHIDPage_GenericDesktop)
        let mouseUsage = Int(kHIDUsage_GD_Mouse)
        let pointerUsage = Int(kHIDUsage_GD_Pointer)

        if let usagePage = readIntProperty(kIOHIDPrimaryUsagePageKey, from: service),
           let usage = readIntProperty(kIOHIDPrimaryUsageKey, from: service),
           usagePage == genericDesktopPage,
           usage == mouseUsage || usage == pointerUsage {
            return true
        }

        if let pairs = readRawProperty(kIOHIDDeviceUsagePairsKey, from: service) as? [[String: Any]] {
            for pair in pairs {
                let page = (pair[kIOHIDDeviceUsagePageKey] as? NSNumber)?.intValue
                let usage = (pair[kIOHIDDeviceUsageKey] as? NSNumber)?.intValue
                if page == genericDesktopPage, usage == mouseUsage || usage == pointerUsage {
                    return true
                }
            }
        }

        return false
    }

    private func readRawProperty(_ key: String, from entry: io_registry_entry_t) -> Any? {
        var current = entry
        var shouldReleaseCurrent = false
        defer {
            if shouldReleaseCurrent {
                IOObjectRelease(current)
            }
        }

        // Check the entry itself and walk up to 3 parent entries for inherited metadata.
        for _ in 0 ..< 4 {
            if let value = IORegistryEntryCreateCFProperty(
                current,
                key as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() {
                return value
            }

            var parent: io_registry_entry_t = 0
            let status = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            if shouldReleaseCurrent {
                IOObjectRelease(current)
            }
            guard status == KERN_SUCCESS, parent != 0 else {
                shouldReleaseCurrent = false
                return nil
            }
            current = parent
            shouldReleaseCurrent = true
        }
        return nil
    }

    private func readStringProperty(_ key: String, from entry: io_registry_entry_t) -> String? {
        readRawProperty(key, from: entry) as? String
    }

    private func readIntProperty(_ key: String, from entry: io_registry_entry_t) -> Int? {
        (readRawProperty(key, from: entry) as? NSNumber)?.intValue
    }

    private func readBoolProperty(_ key: String, from entry: io_registry_entry_t) -> Bool? {
        (readRawProperty(key, from: entry) as? NSNumber)?.boolValue
    }

    private func knownManufacturerName(forVendorID vendorID: Int?) -> String? {
        switch vendorID {
        case 0x046D: "Logitech"
        case 0x05AC: "Apple"
        case 0x1532: "Razer"
        case 0x045E: "Microsoft"
        case 0x1038: "SteelSeries"
        case 0x1B1C: "Corsair"
        case 0x24AE: "Rapoo"
        case 0x0461: "Primax"
        case 0x093A: "PixArt"
        case 0x2717: "Xiaomi"
        case 0x3554: "Keychron"
        default: nil
        }
    }
}
