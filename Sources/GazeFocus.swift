import AppKit
import AVFoundation
import Carbon.HIToolbox
import os
import SwiftUI
import Vision

private let gazeLog = Logger(subsystem: "local.bananaShell", category: "gaze")

/// Experimental: the camera estimates where you are looking and focuses that terminal.
/// Frames are read for eye position and discarded. The camera runs only while
/// bananaShell is the active app and the setting is on.
@MainActor final class GazeFocus: ObservableObject {
    static let shared = GazeFocus()
    static let enabledKey = "gazeFocusEnabled"
    static let calibrationKey = "gazeCalibration"
    static let markerKey = "gazeShowMarker"
    private static let eyesHint = "The camera has to see your eyes. Face a light and look at the circle."
    private static let closeHint = "That look is too close to the previous one. Look away, then back at the circle."
    private static let directionHint = "That is the other way. Look toward this circle."
    private static let fartherHint = "Look farther, out to this circle, and hold still."

    enum Phase: Equatable {
        case off, needsApp, asking, denied, unavailable
        case needsCalibration, running, noFace, paused, displayMissing
    }

    @Published private(set) var phase: Phase = .off
    @Published private(set) var calibrating = false
    @Published private(set) var stepIndex = 0
    @Published private(set) var calibrationHint: String?
    @Published private(set) var holdProgress = 0.0
    /// All circles are recorded and saved; the page says so for a moment before it closes.
    @Published private(set) var calibrationFinished = false

    var terminals: (CGPoint) -> [GazeTerminal] = { _ in [] }
    var focus: (GazeTerminal) -> Void = { _ in }

    var detail: String {
        switch phase {
        case .off: return ""
        case .needsApp: return "Look to focus needs the bananaShell app, so macOS can ask for the camera."
        case .asking: return "macOS will ask for the camera. The picture stays on this Mac and is not saved."
        case .denied: return "Camera access is off. Allow bananaShell in System Settings › Privacy & Security › Camera."
        case .unavailable: return "The camera didn't start. It may be in use by another app."
        case .needsCalibration: return "Calibrate while you sit as you do at the terminal. Look at each circle and hold still."
        case .running: return "On while bananaShell is in front. The camera light stays on."
        case .noFace: return "The camera can't see your face."
        case .paused: return "Paused while bananaShell is in the background. The camera is off."
        case .displayMissing: return "Calibrate again. The display from last time is not connected."
        }
    }

    var canCalibrate: Bool {
        guard !calibrating else { return false }
        switch phase {
        case .needsCalibration, .running, .noFace, .displayMissing: return true
        default: return false
        }
    }

    var markerWindowNumber: Int { marker.isVisible ? marker.windowNumber : 0 }

    private var camera: GazeCamera?
    private var calibration: GazeCalibration?
    private var history = GazeHistory()
    private var smoother = GazeSmoother()
    private var dwell = GazeDwell()
    private let marker = GazeMarker()
    private var markerUntil: Date?
    private var lastFace: Date?
    private var suppressUntil = Date.distantPast
    private var lastCapture = Date.distantPast
    private var calibrationWindow: NSWindow?
    private var keyMonitor: Any?
    private var calibrationFrame: CGRect = .zero
    private var calibrationDisplay: UInt32 = 0
    private var capturedSamples: [(features: GazeFeatures, point: CGPoint)] = []
    private var hold = GazeHold()
    /// The look that started this hold, so a glance away restarts the first pass.
    private var holdAnchor: GazeFeatures?
    /// The center circle, so later circles can require a look in their own direction.
    private var centerLook: GazeFeatures?
    private var directionSince: Date?
    /// When the camera last lost the face during calibration. A short gap is a blink and keeps the hold.
    private var calibrationGap: Date?
    private var closeSince: Date?
    private var lastReport = Date.distantPast
    /// A terminal the user just blurred. The next automatic focus of that same look is skipped,
    /// so a click or shortcut can let go of the keyboard while they are still looking at it.
    private var skipFocus: (window: UUID, session: Int)?
    private var unseenSince: Date?
    /// The terminals on the page last looked at. Session numbers are not reused within a window.
    private var shownSessions: Set<Int> = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.calibrationKey),
           let saved = try? JSONDecoder().decode(GazeCalibration.self, from: data),
           saved.version == GazeCalibration.currentVersion {
            calibration = saved
        }
    }

    func setEnabled(_ on: Bool) {
        if !on {
            stop()
            setPhase(.off)
            return
        }
        begin()
    }

    func appBecameActive() {
        guard UserDefaults.standard.bool(forKey: Self.enabledKey) else { return }
        begin()
    }

    func appResignedActive() {
        guard UserDefaults.standard.bool(forKey: Self.enabledKey) else { return }
        cancelCalibration()
        stopCamera()
        if phase != .denied && phase != .needsApp && phase != .unavailable { setPhase(.paused) }
    }

    func stop() {
        cancelCalibration()
        stopCamera()
    }

    func beginCalibration() {
        guard canCalibrate, let screen = NSApp.keyWindow?.screen ?? NSScreen.main else { return }
        calibrationFrame = screen.frame
        calibrationDisplay = Self.displayID(of: screen)
        stepIndex = 0
        calibrationHint = nil
        lastCapture = .distantPast
        history.reset()
        capturedSamples = []
        centerLook = nil
        smoother.reset()
        calibrationGap = nil
        lastReport = .distantPast
        resetHold()
        calibrating = true
        marker.hide()
        let window = GazeCalibrationWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .screenSaver
        window.backgroundColor = .white
        window.appearance = NSAppearance(named: .aqua)
        window.hasShadow = false
        window.isMovable = false
        window.animationBehavior = .none
        window.title = "Calibrate Look to Focus"
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: GazeCalibrationOverlay(gaze: self))
        calibrationWindow = window
        window.makeKeyAndOrderFront(nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let code = Int(event.keyCode)
            let held = event.isARepeat
            let swallow = MainActor.assumeIsolated { () -> Bool in
                guard code == kVK_Escape else { return false }
                if !held { self.cancelCalibration() }
                return true
            }
            return swallow ? nil : event
        }
    }

    /// The ring fills while the look stays steady on the circle. An earlier calibration is not used:
    /// steering its estimate into the circle would record that guess instead of the look, and a poor
    /// estimate could never be replaced.
    private func steerCalibration(_ features: GazeFeatures?, at now: Date) {
        guard !calibrationFinished else { return }
        guard features != nil else {
            if calibrationGap == nil { calibrationGap = now }
            if let gap = calibrationGap, now.timeIntervalSince(gap) > 0.5 {
                resetHold()
                if calibrationHint == nil { calibrationHint = Self.eyesHint }
            }
            return
        }
        calibrationGap = nil
        if calibrationHint == Self.eyesHint { calibrationHint = nil }
        let median = history.median(at: now)
        let tooClose: Bool
        if let median, let previous = capturedSamples.last?.features {
            tooClose = !GazeCalibration.changedEnough(median, from: previous)
        } else {
            tooClose = false
        }
        let steady = lookHolding(median)
        let aim = aim(of: median)
        let holding = steady && aim == .ready
        if let median, !holding || tooClose, now.timeIntervalSince(lastReport) >= 1 {
            lastReport = now
            let reason = !steady ? "unsteady" : aim == .away ? "away" : aim == .short ? "short" : "close"
            report(reason, median)
        }
        let outcome = hold.update(inside: holding, at: now, reject: holding && tooClose)
        if holdProgress != outcome.progress { holdProgress = outcome.progress }
        if outcome.blocked {
            directionSince = nil
            if closeSince == nil { closeSince = now }
            if let started = closeSince, now.timeIntervalSince(started) > 0.25 {
                calibrationHint = Self.closeHint
            }
        } else if steady && aim != .ready {
            closeSince = nil
            if directionSince == nil { directionSince = now }
            if let started = directionSince, now.timeIntervalSince(started) > 0.25 {
                calibrationHint = aim == .away ? Self.directionHint : Self.fartherHint
            }
        } else {
            closeSince = nil
            directionSince = nil
            if calibrationHint == Self.closeHint || calibrationHint == Self.directionHint
                || calibrationHint == Self.fartherHint
                || outcome.progress > 0 {
                calibrationHint = nil
            }
        }
        guard outcome.complete, let median else { return }
        acceptCircle(median, at: now)
    }

    /// Later circles compare with the center look, so the opposite direction cannot fill the ring.
    private func aim(of median: GazeFeatures?) -> GazeCalibration.Aim {
        guard let median, let centerLook, stepIndex > 0, stepIndex < GazeCalibration.steps.count else { return .ready }
        return GazeCalibration.aim(median, at: GazeCalibration.steps[stepIndex].point, from: centerLook)
    }

    /// A steady look at the circle. The anchor is the look that opened this hold; glancing away starts over.
    private func lookHolding(_ median: GazeFeatures?) -> Bool {
        guard let median else { return false }
        if holdAnchor == nil { holdAnchor = median }
        guard let holdAnchor, GazeHold.settled(median, near: holdAnchor) else {
            self.holdAnchor = nil
            return false
        }
        return true
    }

    private func acceptCircle(_ features: GazeFeatures, at now: Date) {
        guard calibrating, stepIndex < GazeCalibration.steps.count else { return }
        guard now.timeIntervalSince(lastCapture) > 0.3 else { return }
        let step = GazeCalibration.steps[stepIndex]
        if let centerLook, stepIndex > 0 {
            switch GazeCalibration.aim(features, at: step.point, from: centerLook) {
            case .ready:
                break
            case .away:
                calibrationHint = Self.directionHint
                return
            case .short:
                calibrationHint = Self.fartherHint
                return
            }
        }
        if let previous = capturedSamples.last?.features, !GazeCalibration.changedEnough(features, from: previous) {
            _ = hold.update(inside: true, at: now, reject: true)
            holdProgress = 0
            calibrationHint = Self.closeHint
            return
        }
        lastCapture = now
        report("recorded", features)
        let point = CGPoint(x: calibrationFrame.minX + step.point.x * calibrationFrame.width,
                            y: calibrationFrame.minY + step.point.y * calibrationFrame.height)
        capturedSamples.append((features: features, point: point))
        if capturedSamples.count == 1 { centerLook = features }
        calibrationHint = nil
        history.reset()
        smoother.reset()
        resetHold()
        guard capturedSamples.count == GazeCalibration.steps.count else {
            stepIndex = capturedSamples.count
            return
        }
        let screenMM = GazeGeometry.millimeters(of: calibrationDisplay)
        guard calibrationDisplay != 0, let fit = GazeCalibration.fit(capturedSamples, displayID: calibrationDisplay, frame: calibrationFrame, screenMM: screenMM) else {
            let moved = GazeCalibration.eyesMoved(capturedSamples)
            let summary = capturedSamples.map { sample -> String in
                let features = sample.features
                return String(format: "p(%.3f,%.3f) yaw %.3f pitch %.3f", features.pupilX, features.pupilY, features.yaw, features.pitch)
            }.joined(separator: " | ")
            gazeLog.error("Look to focus calibration rejected: \(summary, privacy: .public)")
            capturedSamples = []
            centerLook = nil
            stepIndex = 0
            history.reset()
            smoother.reset()
            resetHold()
            calibrationHint = moved
                ? "Those looks didn't line up. Sit as you do at the terminal, look at each circle, and try again."
                : "The camera couldn't see your eyes move. Face a light and hold still on each circle."
            return
        }
        if let data = try? JSONEncoder().encode(fit) {
            UserDefaults.standard.set(data, forKey: Self.calibrationKey)
        }
        calibration = fit
        smoother.reset()
        dwell.reset()
        setPhase(.running)
        calibrationFinished = true
        let window = calibrationWindow
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
            // Escape may have closed this page already, and another calibration may have started.
            guard let self, self.calibrationFinished, self.calibrationWindow === window else { return }
            self.markerUntil = Date().addingTimeInterval(4)
            self.cancelCalibration()
        }
    }

    /// Numbers only, to tune how far a look has to move. Read them with
    /// `log show --last 10m --predicate 'subsystem == "local.bananaShell" AND category == "gaze"'`.
    private func report(_ outcome: String, _ features: GazeFeatures) {
        let origin = centerLook ?? features
        let line = String(format: "pupil (%.3f,%.3f) yaw %.3f pitch %.3f from center (%.3f,%.3f) %.3f %.3f distance %.0f",
                          features.pupilX, features.pupilY, features.yaw, features.pitch,
                          features.pupilX - origin.pupilX, features.pupilY - origin.pupilY,
                          features.yaw - origin.yaw, features.pitch - origin.pitch, features.eyeZ)
        gazeLog.notice("Calibration circle \(self.stepIndex + 1) \(outcome, privacy: .public): \(line, privacy: .public)")
    }

    private func resetHold() {
        hold.reset()
        holdAnchor = nil
        directionSince = nil
        if holdProgress != 0 { holdProgress = 0 }
        closeSince = nil
    }

    func cancelCalibration() {
        guard calibrating || calibrationWindow != nil || keyMonitor != nil else { return }
        calibrating = false
        calibrationFinished = false
        calibrationHint = nil
        calibrationGap = nil
        centerLook = nil
        capturedSamples = []
        smoother.reset()
        resetHold()
        let monitor = keyMonitor
        keyMonitor = nil
        let window = calibrationWindow
        calibrationWindow = nil
        DispatchQueue.main.async {
            if let monitor { NSEvent.removeMonitor(monitor) }
            window?.orderOut(nil)
        }
    }

    /// The user released this terminal on purpose. Don't immediately focus it again.
    func yield(window: UUID, session: Int) {
        skipFocus = (window, session)
    }

    func dismissMarkerPreview() {
        markerUntil = nil
        marker.hide()
    }

    func openCameraSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Camera",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera",
        ]
        for raw in urls {
            guard let url = URL(string: raw), NSWorkspace.shared.open(url) else { continue }
            return
        }
    }

    private static var usageDeclared: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil
    }

    private func begin() {
        guard Self.usageDeclared else { setPhase(.needsApp); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startCamera()
            if phase == .off || phase == .paused || phase == .asking {
                setPhase(calibration == nil ? .needsCalibration : .running)
            }
        case .notDetermined:
            setPhase(.asking)
            AVCaptureDevice.requestAccess(for: .video) { allowed in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard UserDefaults.standard.bool(forKey: Self.enabledKey) else { return }
                        if allowed { self.startCamera(); self.setPhase(self.calibration == nil ? .needsCalibration : .running) }
                        else { self.setPhase(.denied) }
                    }
                }
            }
        default:
            setPhase(.denied)
        }
    }

    private func startCamera() {
        if camera == nil { camera = GazeCamera(onEvent: GazeFocus.deliver) }
        camera?.start()
    }

    /// Hops off the camera queue. The camera calls this from its own queue.
    nonisolated private static func deliver(_ event: GazeCamera.Event) {
        DispatchQueue.main.async { MainActor.assumeIsolated { GazeFocus.shared.handle(event) } }
    }

    private func stopCamera() {
        camera?.stop()
        marker.hide()
        smoother.reset()
        dwell.reset()
        lastFace = nil
        unseenSince = nil
    }

    private func handle(_ event: GazeCamera.Event) {
        guard UserDefaults.standard.bool(forKey: Self.enabledKey) else { return }
        switch event {
        case .running:
            if !calibrating { setPhase(calibration == nil ? .needsCalibration : .running) }
        case .unavailable:
            if !calibrating { setPhase(.unavailable) }
        case .sample(let features):
            receive(features)
        }
    }

    private func receive(_ features: GazeFeatures?) {
        let now = Date()
        if let features {
            history.add(features, at: now)
            lastFace = now
            unseenSince = nil
        }
        if calibrating {
            steerCalibration(features, at: now)
            return
        }
        guard NSApp.isActive else { return }
        guard let features else {
            noteGap(at: now)
            return
        }
        guard let calibration else { setPhase(.needsCalibration); return }
        guard let screen = screen(matching: calibration.displayID) else {
            setPhase(.displayMissing)
            marker.hide()
            return
        }
        if phase != .running { setPhase(.running) }
        let raw = calibration.point(features, on: screen.frame, screenMM: GazeGeometry.millimeters(of: calibration.displayID))
        guard raw.x.isFinite, raw.y.isFinite else { return }
        // A look at the edge often lands past it. Choose with the same on-screen point the marker shows.
        let estimate = smoother.add(raw, jumpLimit: max(screen.frame.width, screen.frame.height) * 0.4)
        let point = clamped(estimate, to: screen.frame)
        if showsMarker(at: now) { marker.show(at: point) } else { marker.hide() }
        if NSEvent.pressedMouseButtons != 0 { suppressUntil = now.addingTimeInterval(0.6) }
        let tiles = GazePicker.nearScreen(estimate, screen.frame) ? terminals(point) : []
        let shown = Set(tiles.map(\.session))
        // Another page or group takes the keyboard away from the old terminal. Forget that it was
        // already focused, so the look can focus again, even after a quick trip back to the same page.
        if !shown.isEmpty, shown != shownSessions {
            shownSessions = shown
            dwell.reset()
            skipFocus = nil
        }
        let looking = GazePicker.choose(point, among: tiles, staying: dwell.armed)
        if let skipFocus, let looking, looking.window != skipFocus.window || looking.session != skipFocus.session {
            self.skipFocus = nil
        }
        if now < suppressUntil || NSApp.modalWindow != nil {
            dwell.postpone(until: now)
            return
        }
        if let target = dwell.focus(looking, at: now) {
            if dwell.armed == nil { skipFocus = nil }
            if let skipFocus, skipFocus.window == target.window && skipFocus.session == target.session {
                self.skipFocus = nil
                return
            }
            focus(target)
        } else if dwell.armed == nil {
            skipFocus = nil
        }
    }

    private func noteGap(at now: Date) {
        if unseenSince == nil { unseenSince = now }
        _ = dwell.focus(nil, at: now)
        if dwell.armed == nil { skipFocus = nil }
        let quiet = now.timeIntervalSince(lastFace ?? unseenSince ?? now)
        guard quiet > 0.7 else { return }
        smoother.reset()
        marker.hide()
        if calibration != nil, phase == .running { setPhase(.noFace) }
    }

    private func showsMarker(at now: Date) -> Bool {
        if let markerUntil, now < markerUntil { return true }
        return UserDefaults.standard.bool(forKey: Self.markerKey)
    }

    private func clamped(_ point: CGPoint, to frame: CGRect) -> CGPoint {
        CGPoint(x: min(max(point.x, frame.minX + 8), frame.maxX - 8),
                y: min(max(point.y, frame.minY + 8), frame.maxY - 8))
    }

    private func setPhase(_ next: Phase) {
        guard phase != next else { return }
        phase = next
    }

    static func displayID(of screen: NSScreen) -> UInt32 {
        switch screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] {
        case let number as NSNumber: return number.uint32Value
        case let number as UInt32: return number
        default: return 0
        }
    }

    private func screen(matching id: UInt32) -> NSScreen? {
        guard id != 0 else { return nil }
        return NSScreen.screens.first { Self.displayID(of: $0) == id }
    }
}

/// The part of a terminal view that is actually on screen.
enum GazeViews {
    static func visibleScreenRect(of view: NSView) -> CGRect? {
        guard let window = view.window, window.isVisible, !window.isMiniaturized,
              view.superview != nil, !view.isHiddenOrHasHiddenAncestor else { return nil }
        var visible = view.convert(view.bounds, to: nil)
        if let clip = view.enclosingScrollView?.contentView {
            visible = visible.intersection(clip.convert(clip.bounds, to: nil))
        }
        if let content = window.contentView { visible = visible.intersection(content.bounds) }
        guard visible.width > 24, visible.height > 24 else { return nil }
        let onScreen = window.convertToScreen(visible)
        guard let screen = window.screen else { return onScreen }
        let shown = onScreen.intersection(screen.frame)
        return shown.width > 24 && shown.height > 24 ? shown : nil
    }
}

private final class GazeCalibrationWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct GazeCalibrationOverlay: View {
    @ObservedObject var gaze: GazeFocus

    var body: some View {
        GazeCalibrationScreen(index: gaze.stepIndex, progress: gaze.holdProgress, hint: gaze.calibrationHint,
                              finished: gaze.calibrationFinished, cancel: gaze.cancelCalibration)
    }
}

/// The calibration page. It is plain white so the display lights the face for the camera, and quiet
/// apart from the target: anything else that moves would pull the eyes away from it.
struct GazeCalibrationScreen: View {
    let index: Int
    let progress: Double
    let hint: String?
    let finished: Bool
    let cancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let ink = Color(white: 0.11)
    private let quiet = Color(white: 0.42)
    private let line = Color(white: 0.88)

    var body: some View {
        let count = GazeCalibration.steps.count
        let current = min(max(index, 0), count - 1)
        let step = GazeCalibration.steps[current]
        GeometryReader { geo in
            ZStack {
                Color.white
                if finished {
                    done.position(x: geo.size.width / 2, y: geo.size.height / 2)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
                } else {
                    target
                        .position(x: step.point.x * geo.size.width, y: (1 - step.point.y) * geo.size.height)
                        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.88), value: current)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(step.title)
                        .accessibilityValue("\(Int(progress * 100)) percent")
                    // Between the center and bottom circles, the one band no circle covers.
                    caption(step.title, toward: current > 0)
                        .position(x: geo.size.width / 2, y: geo.size.height * 0.68)
                }
            }
            .animation(.easeOut(duration: 0.25), value: finished)
            .overlay(alignment: .topLeading) { steps(current, of: count).frame(height: 32).padding(.top, 26).padding(.leading, 32) }
            .overlay(alignment: .topTrailing) { if !finished { cancelButton.padding(26) } }
        }
        .environment(\.colorScheme, .light)
        .ignoresSafeArea()
    }

    /// The ring fills with the hold while the halo closes in on the dot, which keeps the eyes on its center.
    private var target: some View {
        let diameter = GazeHold.radius * 2
        return ZStack {
            Circle().fill(Color(white: 0.955)).scaleEffect(1 - 0.62 * progress)
            Circle().strokeBorder(line, lineWidth: 5)
            Circle().inset(by: 2.5)
                .trim(from: 0, to: progress)
                .stroke(ink, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(progress > 0 ? 1 : 0)
            Circle().fill(ink).frame(width: 22, height: 22)
            Circle().fill(.white).frame(width: 6, height: 6)
        }
        .frame(width: diameter, height: diameter)
        .animation(.linear(duration: 0.1), value: progress)
        .allowsHitTesting(false)
    }

    private func caption(_ title: String, toward: Bool) -> some View {
        let advice = toward ? "Turn your head slightly toward it" : "Sit as you do at the terminal"
        return VStack(spacing: 8) {
            Text(title)
                .font(TabTypography.suite(size: 22, weight: .semibold))
                .foregroundStyle(ink)
            HStack(spacing: 6) {
                if hint != nil { Image(systemName: "exclamationmark.circle.fill").accessibilityHidden(true) }
                Text(hint ?? "\(advice) and hold still for \(Int(GazeHold.duration)) seconds.")
            }
            .font(TabTypography.suite(size: 14, weight: .medium))
            .foregroundStyle(hint == nil ? quiet : Color(red: 0.70, green: 0.32, blue: 0.02))
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 560)
        .allowsHitTesting(false)
    }

    private func steps(_ current: Int, of count: Int) -> some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { item in
                Capsule()
                    .fill(finished || item < current ? ink : item == current ? Color(white: 0.6) : line)
                    .frame(width: !finished && item == current ? 22 : 7, height: 7)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(finished ? "Calibrated" : "Circle \(current + 1) of \(count)")
    }

    private var cancelButton: some View {
        Button(action: cancel) {
            HStack(spacing: 8) {
                Text("Cancel").foregroundStyle(ink)
                Text("esc").foregroundStyle(quiet)
            }
            .font(TabTypography.suite(size: 13, weight: .medium))
            .padding(.horizontal, 14).frame(height: 32)
            .background(Color(white: 0.955), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cancel calibration")
    }

    private var done: some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark")
                .font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 84, height: 84).background(ink, in: Circle())
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Calibrated").font(TabTypography.suite(size: 22, weight: .semibold)).foregroundStyle(ink)
                Text("Look at a terminal to focus it.").font(TabTypography.suite(size: 14, weight: .medium)).foregroundStyle(quiet)
            }
        }
    }
}

/// A dot at the estimated look, drawn only while the marker setting is on.
private final class GazeMarker {
    private var panel: NSPanel?
    var isVisible: Bool { panel?.isVisible == true }
    var windowNumber: Int { panel?.windowNumber ?? 0 }

    func show(at point: CGPoint) {
        let side: CGFloat = 14
        let panel = self.panel ?? make(side)
        self.panel = panel
        panel.setFrame(CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side), display: true)
        panel.contentView?.frame = CGRect(origin: .zero, size: CGSize(width: side, height: side))
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() { panel?.orderOut(nil) }

    private func make(_ side: CGFloat) -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: side, height: side),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let dot = NSView(frame: CGRect(origin: .zero, size: CGSize(width: side, height: side)))
        dot.wantsLayer = true
        dot.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.92).cgColor
        dot.layer?.cornerRadius = side / 2
        dot.layer?.borderWidth = 2
        dot.layer?.borderColor = NSColor.black.withAlphaComponent(0.35).cgColor
        panel.contentView = dot
        return panel
    }
}

private final class GazeCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Event {
        case running, unavailable
        case sample(GazeFeatures?)
    }

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "bananashell.gaze")
    private let onEvent: (Event) -> Void
    private var accept = false
    private var configured = false
    private var last = Date.distantPast

    init(onEvent: @escaping (Event) -> Void) { self.onEvent = onEvent }

    func start() { queue.async { [weak self] in self?.startOnQueue() } }
    func stop() { queue.async { [weak self] in self?.stopOnQueue() } }

    private func startOnQueue() {
        accept = true
        if session.isRunning { emit(.running); return }
        if !configured {
            guard configure() else { emit(.unavailable); return }
            configured = true
        }
        session.startRunning()
        emit(session.isRunning ? .running : .unavailable)
    }

    private func configure() -> Bool {
        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        } else if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        } else {
            session.sessionPreset = .medium
        }
        guard let device = device(), let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            session.commitConfiguration()
            return false
        }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            session.commitConfiguration()
            return false
        }
        session.addOutput(output)
        // Leave the buffer as the sensor captured it. Screen left and right are applied later;
        // a mirrored preview would swap them again.
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        session.commitConfiguration()
        pace(device)
        return true
    }

    private func stopOnQueue() {
        accept = false
        if session.isRunning { session.stopRunning() }
    }

    private func device() -> AVCaptureDevice? {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
        if #available(macOS 14.0, *) {
            types.append(.continuityCamera)
            types.append(.externalUnknown)
        }
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
        return found.first { $0.deviceType == .builtInWideAngleCamera } ?? found.first ?? AVCaptureDevice.default(for: .video)
    }

    private func pace(_ device: AVCaptureDevice) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        let fps = CMTime(value: 1, timescale: 15)
        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        guard ranges.contains(where: { $0.minFrameRate <= 15 && $0.maxFrameRate >= 15 }) else { return }
        device.activeVideoMinFrameDuration = fps
        device.activeVideoMaxFrameDuration = fps
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard accept else { return }
        let now = Date()
        guard now.timeIntervalSince(last) >= 1.0 / 12 else { return }
        last = now
        autoreleasepool { emit(.sample(features(in: sampleBuffer))) }
    }

    private func features(in sampleBuffer: CMSampleBuffer) -> GazeFeatures? {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return nil }
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up, options: [:])
        // A landmarks request that finds the face itself reports yaw 0 and no pitch. Revision 3 of the
        // rectangles request measures both, and the landmarks keep them when they start from that face.
        let finder = VNDetectFaceRectanglesRequest()
        finder.revision = VNDetectFaceRectanglesRequestRevision3
        guard (try? handler.perform([finder])) != nil,
              let found = finder.results?.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }),
              found.confidence > 0.5, let yaw = found.yaw?.doubleValue, let pitch = found.pitch?.doubleValue else { return nil }
        let request = VNDetectFaceLandmarksRequest()
        request.revision = VNDetectFaceLandmarksRequestRevision3
        if VNDetectFaceLandmarksRequest.revision(VNDetectFaceLandmarksRequestRevision3, supportsConstellation: .constellation76Points) {
            request.constellation = .constellation76Points
        }
        request.inputFaceObservations = [found]
        guard (try? handler.perform([request])) != nil, let landmarks = request.results?.first?.landmarks else { return nil }
        let size = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
        // Each eye has its own resting offset, so one eye alone would read as a different look.
        guard let left = pupilOffset(landmarks.leftPupil, eye: landmarks.leftEye, size: size),
              let right = pupilOffset(landmarks.rightPupil, eye: landmarks.rightEye, size: size) else { return nil }
        let pupil = CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2)
        let placed = eyePosition(landmarks, size: size)
        // The sensor faces the user, so image-right is screen-left. Vision's positive yaw turns
        // toward image-right and its positive pitch nods down, so both flip. Stored features use screen directions.
        return GazeFeatures(pupilX: -Double(pupil.x), pupilY: Double(pupil.y),
                            yaw: -yaw, pitch: -pitch,
                            eyeX: placed.x, eyeY: placed.y, eyeZ: placed.z)
    }

    /// Eyes in front of the camera, from how far apart they appear and where they sit in the frame.
    private func eyePosition(_ landmarks: VNFaceLandmarks2D, size: CGSize) -> GazeEye {
        let left = eyeBox(landmarks.leftEye, size: size)
        let right = eyeBox(landmarks.rightEye, size: size)
        let mid: CGPoint
        let separation: Double
        switch (left, right) {
        case let (l?, r?):
            mid = CGPoint(x: (l.center.x + r.center.x) / 2, y: (l.center.y + r.center.y) / 2)
            separation = hypot(Double(l.center.x - r.center.x), Double(l.center.y - r.center.y))
        case let (l?, nil):
            mid = l.center
            separation = Double(l.width) * GazeGeometry.interocularMillimeters / 28
        case let (nil, r?):
            mid = r.center
            separation = Double(r.width) * GazeGeometry.interocularMillimeters / 28
        default:
            return .seated
        }
        return GazeGeometry.eyePosition(midX: Double(mid.x), midY: Double(mid.y), separation: separation,
                                        imageWidth: Double(size.width), imageHeight: Double(size.height)) ?? .seated
    }

    private func eyeBox(_ eye: VNFaceLandmarkRegion2D?, size: CGSize) -> (center: CGPoint, width: CGFloat)? {
        guard let eye else { return nil }
        let pixels = eye.pointsInImage(imageSize: size).map { CGPoint(x: $0.x, y: size.height - $0.y) }
        guard pixels.count >= 4, let center = GazeEyes.center(pixels) else { return nil }
        let xs = pixels.map(\.x)
        guard let minX = xs.min(), let maxX = xs.max(), maxX - minX > 2 else { return nil }
        return (center, maxX - minX)
    }

    private func pupilOffset(_ pupil: VNFaceLandmarkRegion2D?, eye: VNFaceLandmarkRegion2D?, size: CGSize) -> CGPoint? {
        guard let eye, let point = pupil?.pointsInImage(imageSize: size).first else { return nil }
        return GazeEyes.offset(pupil: CGPoint(x: point.x, y: size.height - point.y),
                               eye: eye.pointsInImage(imageSize: size).map { CGPoint(x: $0.x, y: size.height - $0.y) })
    }

    private func emit(_ event: Event) {
        guard accept || event.isUnavailable else { return }
        onEvent(event)
    }
}

private extension GazeCamera.Event {
    var isUnavailable: Bool {
        if case .unavailable = self { return true }
        return false
    }
}
