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
        return productID.formatted(.number)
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
    // MARK: Lifecycle

    init(
        id: UUID = UUID(),
        timestamp: Date,
        buttonNumber: Int,
        phase: Phase,
        eventTypeName: String,
        modifiers: [String],
        clickCount: Int,
        source: EventSource,
        customLabel: String? = nil,
        extraDetail: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.buttonNumber = buttonNumber
        self.phase = phase
        self.eventTypeName = eventTypeName
        self.modifiers = modifiers
        self.clickCount = clickCount
        self.source = source
        self.customLabel = customLabel
        self.extraDetail = extraDetail
    }

    // MARK: Internal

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
        case ioHID = "IOHID"
        case both = "IOHID + CGEventTap"
        case nsEvent = "NSEvent"
    }

    let id: UUID
    let timestamp: Date
    let buttonNumber: Int
    let phase: Phase
    let eventTypeName: String
    let modifiers: [String]
    let clickCount: Int
    let source: EventSource
    let customLabel: String?
    let extraDetail: String?

    var buttonName: String {
        if let customLabel, !customLabel.isEmpty {
            return customLabel
        }
        switch buttonNumber {
        case 0:
            return String(localized: "mouse.recognition.button.left")
        case 1:
            return String(localized: "mouse.recognition.button.right")
        case 2:
            return String(localized: "mouse.recognition.button.middle")
        case 3:
            return String(localized: "mouse.recognition.button.side_back")
        case 4:
            return String(localized: "mouse.recognition.button.side_forward")
        case -10:
            return String(localized: "mouse.recognition.button.wheel_left")
        case -11:
            return String(localized: "mouse.recognition.button.wheel_right")
        default:
            return String(localized: "mouse.recognition.button.side \(max(1, buttonNumber - 2))")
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

    func merged(with other: MouseButtonEventRecord) -> MouseButtonEventRecord {
        let mergedSource: EventSource = (source == other.source) ? source : .both
        let mergedModifiers = modifiers.isEmpty ? other.modifiers : modifiers
        let mergedClickCount = max(clickCount, other.clickCount)
        let mergedExtra: String? = switch (extraDetail, other.extraDetail) {
        case let (lhs?, rhs?) where lhs != rhs:
            "\(lhs) · \(rhs)"
        case let (lhs?, _):
            lhs
        case let (nil, rhs?):
            rhs
        case (nil, nil):
            nil
        }
        return MouseButtonEventRecord(
            id: id,
            timestamp: timestamp,
            buttonNumber: buttonNumber,
            phase: phase,
            eventTypeName: source == .cgEventTap ? eventTypeName : other.eventTypeName,
            modifiers: mergedModifiers,
            clickCount: mergedClickCount,
            source: mergedSource,
            customLabel: customLabel ?? other.customLabel,
            extraDetail: mergedExtra
        )
    }
}

// MARK: - MouseRecognitionInspector

/// Reads connected mouse hardware metadata via IOKit IORegistry and listens for
/// live mouse button events at both the raw HID layer (IOHIDManager, bypassing
/// other apps' CGEventTap interception) and the system event layer (CGEventTap / NSEvent).
final class MouseRecognitionInspector: ObservableObject {
    // MARK: Lifecycle

    deinit {
        stop()
    }

    // MARK: Internal

    enum CaptureMode: Equatable {
        case idle
        case hidAndCGEventTap
        case cgEventTapOnly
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
    @Published var isInputMonitoringGranted: Bool = false

    var selectedDevice: MouseHardwareInfo? {
        if let selectedDeviceID, let matched = devices.first(where: { $0.id == selectedDeviceID }) {
            return matched
        }
        return devices.first
    }

    /// Any extra physical buttons beyond the standard 5 (buttonNumber >= 5) seen in this session.
    var extraSeenButtons: [Int] {
        seenButtonNumbers.filter { $0 >= 5 }.sorted()
    }

    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        stop()

        isAccessibilityTrusted = AXIsProcessTrusted()
        isInputMonitoringGranted = checkInputMonitoringPermission()
        refreshDevices()

        let cgStarted = startCGEventTap()
        if !cgStarted {
            startNSEventFallback()
        }

        let hidStarted = isInputMonitoringGranted && startIOHIDManager()

        if hidStarted, cgStarted {
            captureMode = .hidAndCGEventTap
        } else if cgStarted {
            captureMode = .cgEventTapOnly
        } else {
            captureMode = .nsEventFallback
        }
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))

        stopIOHIDManager()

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
        lastHIDElementValues.removeAll()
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

    func requestInputMonitoringAndOpenSettings() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
        // Re-check immediately in case it was already enabled.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            let granted = checkInputMonitoringPermission()
            isInputMonitoringGranted = granted
            if granted, hidManager == nil {
                start()
            }
        }
    }

    func refreshDevices() {
        isAccessibilityTrusted = AXIsProcessTrusted()
        let wasGranted = isInputMonitoringGranted
        isInputMonitoringGranted = checkInputMonitoringPermission()

        let scanned = scanConnectedMouseDevices()
        devices = scanned

        if let currentID = selectedDeviceID, scanned.contains(where: { $0.id == currentID }) {
            // Keep existing selection.
        } else {
            selectedDeviceID = scanned.first?.id
        }

        if !wasGranted, isInputMonitoringGranted, captureMode != .idle {
            start()
        }
    }

    // MARK: Private

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var installedRunLoop: CFRunLoop?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var hidManager: IOHIDManager?
    private var hidRunLoop: CFRunLoop?
    private var lastHIDElementValues: [String: Int] = [:]

    private let maxRecentEvents = 14
    private let mergeWindowSeconds: TimeInterval = 0.045

    private func checkInputMonitoringPermission() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    // MARK: - IOHIDManager Raw Hardware Capture

    private func startIOHIDManager() -> Bool {
        stopIOHIDManager()

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

        // Match standard mouse/pointer collections PLUS all sibling collections (Consumer / Keyboard / Vendor)
        // belonging to external mouse devices so multi-interface BLE mice (e.g. Logitech M720) report side/thumb keys.
        var criteria: [[String: Any]] = [
            [
                kIOHIDDeviceUsagePageKey: Int(kHIDPage_GenericDesktop),
                kIOHIDDeviceUsageKey: Int(kHIDUsage_GD_Mouse),
            ],
            [
                kIOHIDDeviceUsagePageKey: Int(kHIDPage_GenericDesktop),
                kIOHIDDeviceUsageKey: Int(kHIDUsage_GD_Pointer),
            ],
        ]

        var seenPairs: Set<String> = []
        for device in devices where !device.isBuiltIn {
            if let vendorID = device.vendorID, let productID = device.productID {
                let key = "\(vendorID):\(productID)"
                if seenPairs.insert(key).inserted {
                    criteria.append([
                        kIOHIDVendorIDKey: vendorID,
                        kIOHIDProductIDKey: productID,
                    ])
                }
            }
        }

        IOHIDManagerSetDeviceMatchingMultiple(manager, criteria as CFArray)

        let refcon = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        let valueCallback: IOHIDValueCallback = { context, _, sender, value in
            guard let context else { return }
            let inspector = Unmanaged<MouseRecognitionInspector>.fromOpaque(context).takeUnretainedValue()
            inspector.handleHIDValue(value, sender: sender)
        }
        IOHIDManagerRegisterInputValueCallback(manager, valueCallback, refcon)

        guard let mainLoop = CFRunLoopGetMain() else { return false }
        IOHIDManagerScheduleWithRunLoop(manager, mainLoop, CFRunLoopMode.commonModes.rawValue)

        let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(manager, mainLoop, CFRunLoopMode.commonModes.rawValue)
            return false
        }

        hidManager = manager
        hidRunLoop = mainLoop
        return true
    }

    private func stopIOHIDManager() {
        if let manager = hidManager {
            IOHIDManagerRegisterInputValueCallback(manager, nil, nil)
            if let runLoop = hidRunLoop {
                IOHIDManagerUnscheduleFromRunLoop(manager, runLoop, CFRunLoopMode.commonModes.rawValue)
            }
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
            hidRunLoop = nil
        }
        lastHIDElementValues.removeAll()
    }

    private func handleHIDValue(_ value: IOHIDValue, sender: UnsafeMutableRawPointer?) {
        // Guard against >8-byte vendor report arrays before reading integer value.
        let byteLength = IOHIDValueGetLength(value)
        guard byteLength > 0, byteLength <= MemoryLayout<CFIndex>.size else { return }

        let element = IOHIDValueGetElement(value)
        let usagePage = Int(IOHIDElementGetUsagePage(element))
        let usage = Int(IOHIDElementGetUsage(element))
        guard usage > 0, usage < 0xFFFF else { return }

        let intValue = IOHIDValueGetIntegerValue(value)
        let modifiers = modifierSymbols(from: NSEvent.modifierFlags)

        // Skip pointer X/Y/Z/vertical wheel motion so cursor movement never floods.
        if usagePage == Int(kHIDPage_GenericDesktop) {
            return
        }

        // Consumer horizontal wheel tilt (AC Pan) is relative rather than stateful down/up.
        if usagePage == Int(kHIDPage_Consumer), usage == 0x0238 {
            guard intValue != 0 else { return }
            let buttonNumber = intValue < 0 ? -10 : -11
            let record = MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: buttonNumber,
                phase: .triggered,
                eventTypeName: "HIDPan",
                modifiers: modifiers,
                clickCount: 0,
                source: .ioHID,
                extraDetail: "HID AC Pan (\(intValue))"
            )
            recordEvent(record)
            return
        }

        // Deduplicate unchanged element states so held keys / idle reports don't repeat.
        let cookie = IOHIDElementGetCookie(element)
        let senderKey = sender.map { UInt(bitPattern: $0) } ?? 0
        let stateKey = "\(senderKey):\(cookie):\(usagePage):\(usage)"
        let previousValue = lastHIDElementValues[stateKey]
        if previousValue == intValue {
            return
        }
        lastHIDElementValues[stateKey] = intValue

        // Ignore initial release baseline if we never saw a press.
        if previousValue == nil, intValue == 0 {
            return
        }

        let phase: MouseButtonEventRecord.Phase = intValue != 0 ? .down : .up

        switch usagePage {
        case Int(kHIDPage_Button):
            guard usage >= 1, usage <= 32 else { return }
            let buttonNumber = usage - 1
            let record = MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: buttonNumber,
                phase: phase,
                eventTypeName: phase == .down ? "HIDButtonDown" : "HIDButtonUp",
                modifiers: modifiers,
                clickCount: 0,
                source: .ioHID,
                extraDetail: "HID 0x09:\(usage)"
            )
            recordEvent(record)

        case Int(kHIDPage_Consumer):
            if usage == 0x0224 {
                let record = MouseButtonEventRecord(
                    timestamp: Date(),
                    buttonNumber: 3,
                    phase: phase,
                    eventTypeName: "HIDConsumer",
                    modifiers: modifiers,
                    clickCount: 0,
                    source: .ioHID,
                    extraDetail: "AC Back (0x0224)"
                )
                recordEvent(record)
            } else if usage == 0x0225 {
                let record = MouseButtonEventRecord(
                    timestamp: Date(),
                    buttonNumber: 4,
                    phase: phase,
                    eventTypeName: "HIDConsumer",
                    modifiers: modifiers,
                    clickCount: 0,
                    source: .ioHID,
                    extraDetail: "AC Forward (0x0225)"
                )
                recordEvent(record)
            } else {
                let hex = String(format: "0x%04X", usage)
                let record = MouseButtonEventRecord(
                    timestamp: Date(),
                    buttonNumber: -20,
                    phase: phase,
                    eventTypeName: "HIDConsumer",
                    modifiers: modifiers,
                    clickCount: 0,
                    source: .ioHID,
                    customLabel: String(localized: "mouse.recognition.button.consumer \(hex)"),
                    extraDetail: "HID 0x0C:\(hex)"
                )
                recordEvent(record)
            }

        case Int(kHIDPage_KeyboardOrKeypad):
            // External mice (like Logitech M720 thumb button) can emit HID keyboard usages.
            guard usage >= 0x04, usage <= 0xE7 else { return }
            let hex = String(format: "0x%02X", usage)
            let record = MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: -21,
                phase: phase,
                eventTypeName: "HIDMouseKey",
                modifiers: modifiers,
                clickCount: 0,
                source: .ioHID,
                customLabel: String(localized: "mouse.recognition.button.hid_key \(hex)"),
                extraDetail: "HID 0x07:\(hex)"
            )
            recordEvent(record)

        default:
            if usagePage >= 0xFF00 {
                let pageHex = String(format: "0x%04X", usagePage)
                let usageHex = String(format: "0x%04X", usage)
                let record = MouseButtonEventRecord(
                    timestamp: Date(),
                    buttonNumber: -22,
                    phase: phase,
                    eventTypeName: "HIDVendor",
                    modifiers: modifiers,
                    clickCount: 0,
                    source: .ioHID,
                    customLabel: String(localized: "mouse.recognition.button.vendor \(usageHex)"),
                    extraDetail: "HID \(pageHex):\(usageHex)"
                )
                recordEvent(record)
            }
        }
    }

    // MARK: - CGEventTap Capture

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
        let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: refcon
        ) ?? CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: refcon
        )

        guard let tap else { return false }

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
                source: .cgEventTap
            )
        case .leftMouseUp:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 0,
                phase: .up,
                eventTypeName: "leftMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .cgEventTap
            )
        case .rightMouseDown:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 1,
                phase: .down,
                eventTypeName: "rightMouseDown",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .cgEventTap
            )
        case .rightMouseUp:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 1,
                phase: .up,
                eventTypeName: "rightMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .cgEventTap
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
                source: .cgEventTap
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
                source: .cgEventTap
            )
        case .scrollWheel:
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
                source: .nsEvent
            )
        case .leftMouseUp:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 0,
                phase: .up,
                eventTypeName: "leftMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent
            )
        case .rightMouseDown:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 1,
                phase: .down,
                eventTypeName: "rightMouseDown",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent
            )
        case .rightMouseUp:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: 1,
                phase: .up,
                eventTypeName: "rightMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent
            )
        case .otherMouseDown:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: event.buttonNumber,
                phase: .down,
                eventTypeName: "otherMouseDown",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent
            )
        case .otherMouseUp:
            return MouseButtonEventRecord(
                timestamp: Date(),
                buttonNumber: event.buttonNumber,
                phase: .up,
                eventTypeName: "otherMouseUp",
                modifiers: modifiers,
                clickCount: clickCount,
                source: .nsEvent
            )
        default:
            return nil
        }
    }

    private func recordEvent(_ record: MouseButtonEventRecord) {
        seenButtonNumbers.insert(record.buttonNumber)
        switch record.phase {
        case .down:
            activePressedButtons.insert(record.buttonNumber)
        case .up:
            activePressedButtons.remove(record.buttonNumber)
        case .triggered:
            break
        }

        // Merge back-to-back IOHID + CGEventTap reports for the same physical press/release.
        if let first = recentEvents.first,
           first.buttonNumber == record.buttonNumber,
           first.phase == record.phase,
           first.source != record.source,
           abs(record.timestamp.timeIntervalSince(first.timestamp)) <= mergeWindowSeconds {
            let merged = first.merged(with: record)
            recentEvents[0] = merged
            latestEvent = merged
            return
        }

        latestEvent = record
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
