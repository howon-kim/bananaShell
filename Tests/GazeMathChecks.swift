// Run with: swiftc -parse-as-library Sources/GazeMath.swift Tests/GazeMathChecks.swift -o /tmp/banana-gaze-checks && /tmp/banana-gaze-checks
import CoreGraphics
import Foundation

@main
enum GazeMathChecks {
    static func main() {
        eyes()
        measuredLooks()
        calibration()
        eyeOnlyCalibration()
        collapsedCalibrationFails()
        hold()
        aim()
        picker()
        dwell()
        smoother()
        history()
        print("Gaze calibration, picker, dwell, hold and smoothing checks passed.")
    }

    static func eyes() {
        let open = [CGPoint(x: 20, y: 40), CGPoint(x: 80, y: 40), CGPoint(x: 50, y: 32), CGPoint(x: 50, y: 48)]
        let centered = GazeEyes.offset(pupil: CGPoint(x: 50, y: 40), eye: open)
        precondition(centered != nil && abs(centered!.x) < 0.001 && abs(centered!.y) < 0.001)
        let rightUp = GazeEyes.offset(pupil: CGPoint(x: 65, y: 34), eye: open)
        precondition(rightUp != nil && abs(rightUp!.x - 0.25) < 0.001 && abs(rightUp!.y - 0.1) < 0.001)
        // The lids moved with the pupil. The corners did not, so this is still a look up.
        let raised = [CGPoint(x: 20, y: 40), CGPoint(x: 80, y: 40), CGPoint(x: 50, y: 24), CGPoint(x: 50, y: 40)]
        precondition(GazeEyes.offset(pupil: CGPoint(x: 50, y: 32), eye: raised)!.y > 0.12)
        // Tilting the head rotates the eye and the pupil together.
        func tilt(_ p: CGPoint) -> CGPoint {
            let angle = 0.3, dx = p.x - 50, dy = p.y - 40
            return CGPoint(x: 50 + dx * cos(angle) - dy * sin(angle), y: 40 + dx * sin(angle) + dy * cos(angle))
        }
        let tilted = GazeEyes.offset(pupil: tilt(CGPoint(x: 65, y: 34)), eye: open.map(tilt))
        precondition(tilted != nil && abs(tilted!.x - 0.25) < 0.001 && abs(tilted!.y - 0.1) < 0.001)
        let closed = [CGPoint(x: 20, y: 40), CGPoint(x: 80, y: 40), CGPoint(x: 40, y: 39), CGPoint(x: 60, y: 41)]
        precondition(GazeEyes.offset(pupil: CGPoint(x: 50, y: 40), eye: closed) == nil)
    }

    /// Medians from a laptop camera, in step order. Two passes moved the head freely; one moved only the eyes.
    static func measuredLooks() {
        let passes: [[GazeFeatures]] = [
            [
                features(0.011, 0.080, 0.024, 0.258),
                features(-0.040, 0.082, 0.000, 0.250),
                features(0.060, 0.080, 0.010, 0.262),
                features(0.015, 0.097, 0.012, 0.275),
                features(0.010, 0.062, 0.001, 0.268),
            ],
            [
                features(0.009, 0.076, -0.018, 0.304),
                features(-0.035, 0.080, -0.067, 0.325),
                features(0.055, 0.076, 0.040, 0.390),
                features(-0.001, 0.078, -0.072, 0.363),
                features(0.005, 0.065, -0.065, 0.345),
            ],
            [
                features(0.002, 0.074, -0.034, 0.358),
                features(-0.048, 0.078, -0.028, 0.397),
                features(0.055, 0.079, -0.035, 0.382),
                features(0.009, 0.090, -0.028, 0.402),
                features(0.002, 0.060, -0.026, 0.411),
            ],
        ]
        let frame = CGRect(x: 0, y: 0, width: 1500, height: 950)
        for pass in passes {
            for (index, step) in GazeCalibration.steps.enumerated().dropFirst() {
                precondition(GazeCalibration.aimed(pass[index], at: step.point, from: pass[0]), "\(step.title)")
                precondition(GazeCalibration.changedEnough(pass[index], from: pass[index - 1]), "\(step.title)")
            }
            let left = GazeCalibration.steps[1].point, right = GazeCalibration.steps[2].point
            precondition(GazeCalibration.aim(pass[2], at: left, from: pass[0]) == .away)
            precondition(GazeCalibration.aim(pass[1], at: right, from: pass[0]) == .away)
            let samples = zip(pass, GazeCalibration.steps).map { (features: $0, point: point(Double($1.point.x), Double($1.point.y), frame)) }
            precondition(GazeCalibration.fit(samples, displayID: 1, frame: frame, screenMM: screenMM) != nil)
        }
    }

    static func features(_ pupilX: Double, _ pupilY: Double, _ yaw: Double, _ pitch: Double) -> GazeFeatures {
        GazeFeatures(pupilX: pupilX, pupilY: pupilY, yaw: yaw, pitch: pitch)
    }

    static func point(_ x: Double, _ y: Double, _ frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + x * frame.width, y: frame.minY + y * frame.height)
    }

    static let screenMM = CGSize(width: 320, height: 200)

    /// Pupil and yaw that aim at `fraction` from `eye`. Yaw moves with the pupil, as a real look does.
    static func look(at fraction: CGPoint, eye: GazeEye = .seated) -> GazeFeatures {
        let angles = GazeGeometry.angles(from: eye, to: fraction, screenMM: screenMM)!
        let pupilX = angles.x / 1.38
        let pupilY = angles.y / 1.26
        return GazeFeatures(pupilX: pupilX, pupilY: pupilY, yaw: pupilX * 0.2, pitch: pupilY * 0.2,
                            eyeX: eye.x, eyeY: eye.y, eyeZ: eye.z)
    }

    static func calibration() {
        let frame = CGRect(x: 100, y: 50, width: 1000, height: 800)
        let home = GazeEye.seated
        let center = CGPoint(x: 0.5, y: 0.5)
        let back = GazeGeometry.fraction(from: home, angles: GazeGeometry.angles(from: home, to: center, screenMM: screenMM)!, screenMM: screenMM)
        precondition(back != nil && abs(back!.x - 0.5) < 0.001 && abs(back!.y - 0.5) < 0.001)
        let onImageRight = GazeGeometry.eyePosition(midX: 900, midY: 360, separation: 80, imageWidth: 1280, imageHeight: 720)
        precondition(onImageRight != nil && onImageRight!.x < -20, "image right is screen left, x \(onImageRight!.x)")
        let nearer = GazeGeometry.eyePosition(midX: 640, midY: 360, separation: 90, imageWidth: 1280, imageHeight: 720)
        let farther = GazeGeometry.eyePosition(midX: 640, midY: 360, separation: 45, imageWidth: 1280, imageHeight: 720)
        precondition(nearer != nil && farther != nil && nearer!.z < farther!.z)

        let samples = GazeCalibration.steps.map { step in
            (features: look(at: step.point, eye: home), point: point(Double(step.point.x), Double(step.point.y), frame))
        }
        let fit = GazeCalibration.fit(samples, displayID: 7, frame: frame, screenMM: screenMM)
        precondition(fit != nil)
        for sample in samples {
            let predicted = fit!.point(sample.features, on: frame, screenMM: screenMM)
            precondition(abs(predicted.x - sample.point.x) < 40, "x \(predicted.x) vs \(sample.point.x)")
            precondition(abs(predicted.y - sample.point.y) < 40, "y \(predicted.y) vs \(sample.point.y)")
        }
        // The same gaze direction from a head that has shifted sideways lands elsewhere.
        var shifted = samples[0].features
        shifted.eyeX += 70
        let drifted = fit!.point(shifted, on: frame, screenMM: screenMM)
        precondition(drifted.x > samples[0].point.x + 150, "drift \(drifted.x)")
        // A look aimed at the center from that new seat still hits the center.
        let recentered = fit!.point(look(at: center, eye: GazeEye(x: 70, y: home.y, z: home.z)), on: frame, screenMM: screenMM)
        precondition(abs(recentered.x - samples[0].point.x) < 60, "recentered \(recentered.x)")
        // Leaning in, and a higher face (the screen tilted), still reach the center when the eyes do.
        let leaned = fit!.point(look(at: center, eye: GazeEye(x: home.x, y: home.y, z: 400)), on: frame, screenMM: screenMM)
        let tilted = fit!.point(look(at: center, eye: GazeEye(x: home.x, y: -40, z: home.z)), on: frame, screenMM: screenMM)
        precondition(hypot(leaned.x - samples[0].point.x, leaned.y - samples[0].point.y) < 60)
        precondition(hypot(tilted.x - samples[0].point.x, tilted.y - samples[0].point.y) < 60)
        let data = try? JSONEncoder().encode(fit!)
        let decoded = data.flatMap { try? JSONDecoder().decode(GazeCalibration.self, from: $0) }
        precondition(decoded == fit)
        let stepsX = GazeCalibration.steps.map(\.point.x)
        let stepsY = GazeCalibration.steps.map(\.point.y)
        precondition((stepsX.max()! - stepsX.min()!) > 0.8)
        precondition((stepsY.max()! - stepsY.min()!) > 0.7)
        let still = GazeFeatures(pupilX: 0, pupilY: 0, yaw: 0, pitch: 0)
        precondition(!GazeCalibration.changedEnough(still, from: still))
        precondition(!GazeCalibration.changedEnough(features(0.006, 0.004, 0.02, 0), from: still))
        precondition(GazeCalibration.changedEnough(features(0.04, 0, 0, 0), from: still))
        precondition(GazeCalibration.changedEnough(features(-0.1, 0.02, 0, 0), from: still))
        precondition(GazeCalibration.changedEnough(features(0, 0, 0.07, 0), from: still))
    }

    static func eyeOnlyCalibration() {
        let frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        // Pupil shift only, the size a webcam reports when the head stays still.
        let looks: [(GazeFeatures, CGPoint)] = [
            (features(0.00, 0.00, 0.01, 0.00), CGPoint(x: 0.50, y: 0.50)),
            (features(-0.08, 0.01, -0.02, 0.01), CGPoint(x: 0.18, y: 0.50)),
            (features(0.09, -0.01, 0.03, -0.01), CGPoint(x: 0.82, y: 0.50)),
            (features(0.02, 0.07, 0.00, -0.03), CGPoint(x: 0.50, y: 0.78)),
            (features(-0.01, -0.06, 0.01, 0.04), CGPoint(x: 0.50, y: 0.28)),
        ]
        let samples = looks.map { (features: $0.0, point: point($0.1.x, $0.1.y, frame)) }
        let fit = GazeCalibration.fit(samples, displayID: 3, frame: frame, screenMM: screenMM)
        precondition(fit != nil)
        let left = fit!.point(looks[1].0, on: frame, screenMM: screenMM)
        let right = fit!.point(looks[2].0, on: frame, screenMM: screenMM)
        let up = fit!.point(looks[3].0, on: frame, screenMM: screenMM)
        let down = fit!.point(looks[4].0, on: frame, screenMM: screenMM)
        precondition(right.x - left.x > 300, "left \(left.x) right \(right.x)")
        precondition(up.y - down.y > 200, "down \(down.y) up \(up.y)")
        precondition(GazeCalibration.eyesMoved(samples))
        let still = GazeFeatures(pupilX: 0.01, pupilY: 0.01, yaw: 0.01, pitch: 0.01)
        let unmoved = samples.map { (features: still, point: $0.point) }
        precondition(!GazeCalibration.eyesMoved(unmoved))
    }

    static func collapsedCalibrationFails() {
        let frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let flat = GazeFeatures(pupilX: 0, pupilY: 0, yaw: 0, pitch: 0)
        let samples = GazeCalibration.steps.map { (features: flat, point: point($0.point.x, $0.point.y, frame)) }
        precondition(GazeCalibration.fit(samples, displayID: 1, frame: frame, screenMM: screenMM) == nil)
        precondition(GazeCalibration.fit(Array(samples.prefix(4)), displayID: 1, frame: frame, screenMM: screenMM) == nil)
    }

    static func hold() {
        let start = Date(timeIntervalSinceReferenceDate: 10_000)
        var hold = GazeHold()
        precondition(hold.update(inside: true, at: start, reject: false).progress == 0)
        let early = hold.update(inside: true, at: start.addingTimeInterval(2), reject: false)
        precondition(abs(early.progress - 2.0 / 3.0) < 0.001 && !early.complete && !early.blocked)
        let left = hold.update(inside: false, at: start.addingTimeInterval(2.1), reject: false)
        precondition(left.progress == 0 && !left.complete && !left.blocked)
        precondition(hold.update(inside: true, at: start.addingTimeInterval(3), reject: false).complete == false)
        let done = hold.update(inside: true, at: start.addingTimeInterval(6), reject: false)
        precondition(done.complete && done.progress == 1 && !done.blocked)
        let still = GazeFeatures(pupilX: 0, pupilY: 0, yaw: 0, pitch: 0)
        precondition(GazeHold.settled(features(0.012, 0.008, 0.05, 0), near: still))
        precondition(!GazeHold.settled(features(0.045, 0, 0, 0), near: still))
        precondition(!GazeHold.settled(features(0, 0, 0, 0.22), near: still))

        var blocked = GazeHold()
        let rejected = blocked.update(inside: true, at: start, reject: true)
        precondition(rejected.blocked && rejected.progress == 0 && !rejected.complete)
        let stayed = blocked.update(inside: true, at: start.addingTimeInterval(4), reject: false)
        precondition(stayed.blocked && !stayed.complete)
        let cleared = blocked.update(inside: false, at: start.addingTimeInterval(4.2), reject: false)
        precondition(!cleared.blocked && cleared.progress == 0)
        precondition(!blocked.update(inside: true, at: start.addingTimeInterval(4.3), reject: false).complete)
        let finished = blocked.update(inside: true, at: start.addingTimeInterval(7.3), reject: false)
        precondition(finished.complete && finished.progress == 1)
    }

    static func aim() {
        let center = GazeFeatures(pupilX: 0, pupilY: 0, yaw: 0, pitch: 0)
        let right = CGPoint(x: 0.92, y: 0.5)
        let left = CGPoint(x: 0.08, y: 0.5)
        let up = CGPoint(x: 0.5, y: 0.86)
        let down = CGPoint(x: 0.5, y: 0.14)
        precondition(GazeCalibration.aimed(features(0.09, 0, 0, 0), at: right, from: center))
        precondition(GazeCalibration.aimed(features(0.04, 0, 0, 0), at: right, from: center))
        precondition(!GazeCalibration.aimed(features(0.01, 0, 0.02, 0), at: right, from: center))
        precondition(GazeCalibration.aim(features(0.01, 0, 0, 0), at: right, from: center) == .short)
        precondition(GazeCalibration.aim(features(-0.05, 0, 0, 0), at: right, from: center) == .away)
        precondition(!GazeCalibration.aimed(features(-0.05, 0, 0.2, 0), at: right, from: center))
        precondition(GazeCalibration.aimed(features(0, 0, 0.07, 0), at: right, from: center))
        precondition(GazeCalibration.aimed(features(0, 0, 0.13, 0), at: right, from: center))
        precondition(GazeCalibration.aimed(features(-0.09, 0, 0, 0), at: left, from: center))
        precondition(GazeCalibration.aimed(features(-0.04, 0, 0, 0), at: left, from: center))
        precondition(!GazeCalibration.aimed(features(0.09, 0, 0, 0), at: left, from: center))
        precondition(GazeCalibration.aimed(features(0, 0.09, 0, 0), at: up, from: center))
        precondition(GazeCalibration.aimed(features(0, 0.04, 0, 0), at: up, from: center))
        precondition(GazeCalibration.aimed(features(0, 0.025, 0, 0), at: up, from: center))
        precondition(GazeCalibration.aim(features(0, 0.004, 0, 0), at: up, from: center) == .short)
        precondition(GazeCalibration.aimed(features(0.025, 0, 0, 0), at: right, from: center))
        precondition(GazeCalibration.aimed(features(0, 0, 0, -0.13), at: down, from: center))
        precondition(GazeCalibration.aimed(features(0, 0, 0, -0.07), at: down, from: center))
        precondition(GazeCalibration.aimed(features(0, 0, 0, -0.045), at: down, from: center))
        precondition(GazeCalibration.aimed(features(-0.2, -0.2, 0, 0), at: CGPoint(x: 0.5, y: 0.5), from: center))
    }

    static func picker() {
        let window = UUID()
        let left = GazeTerminal(window: window, session: 1, rect: CGRect(x: 0, y: 0, width: 200, height: 200))
        let right = GazeTerminal(window: window, session: 2, rect: CGRect(x: 210, y: 0, width: 200, height: 200))
        let tiles = [left, right]
        precondition(GazePicker.choose(CGPoint(x: 100, y: 100), among: tiles, staying: nil)?.session == 1)
        precondition(GazePicker.choose(CGPoint(x: 320, y: 100), among: tiles, staying: nil)?.session == 2)
        // Near the border between two tiles neither takes focus, but the tile that has it keeps it.
        precondition(GazePicker.choose(CGPoint(x: 192, y: 100), among: tiles, staying: nil) == nil)
        precondition(GazePicker.choose(CGPoint(x: 192, y: 100), among: tiles, staying: left)?.session == 1)
        precondition(GazePicker.choose(CGPoint(x: 218, y: 100), among: tiles, staying: nil) == nil)
        // No other tile is past an outer edge, so a look at it, or a little beyond, takes focus.
        for (point, session) in [(CGPoint(x: 3, y: 100), 1), (CGPoint(x: -40, y: 100), 1), (CGPoint(x: 100, y: -40), 1),
                                 (CGPoint(x: 320, y: 2), 2), (CGPoint(x: 320, y: 240), 2), (CGPoint(x: 450, y: -40), 2)] {
            precondition(GazePicker.choose(point, among: tiles, staying: nil)?.session == session, "\(point)")
            precondition(GazePicker.choose(point, among: tiles, staying: session == 1 ? right : left)?.session == session, "\(point)")
        }
        precondition(GazePicker.choose(CGPoint(x: 100, y: -120), among: tiles, staying: nil) == nil)
        let screen = CGRect(x: 0, y: 0, width: 1500, height: 900)
        precondition(GazePicker.nearScreen(CGPoint(x: 900, y: -100), screen) && GazePicker.nearScreen(CGPoint(x: 1600, y: 400), screen))
        precondition(!GazePicker.nearScreen(CGPoint(x: 900, y: -300), screen) && !GazePicker.nearScreen(CGPoint(x: 2200, y: 400), screen))
        // The bottom edge of the lower right tile in a 2 by 2 page; the border above it still does not count.
        let quad = [(0, 210), (210, 210), (0, 0), (210, 0)].enumerated().map { index, origin in
            GazeTerminal(window: window, session: index, rect: CGRect(x: origin.0, y: origin.1, width: 200, height: 200))
        }
        precondition(GazePicker.choose(CGPoint(x: 320, y: -6), among: quad, staying: quad[0])?.session == 3)
        precondition(GazePicker.choose(CGPoint(x: 320, y: 190), among: quad, staying: nil) == nil)
        let back = GazeTerminal(window: UUID(), session: 9, rect: CGRect(x: 0, y: 0, width: 400, height: 400))
        let front = GazeTerminal(window: UUID(), session: 3, rect: CGRect(x: 40, y: 40, width: 120, height: 120))
        let stacked = [front, back]
        precondition(GazePicker.choose(CGPoint(x: 100, y: 100), among: stacked, staying: back)?.session == 3)
        precondition(GazePicker.choose(CGPoint(x: 300, y: 300), among: stacked, staying: front)?.session == 9)
    }

    static func dwell() {
        let tile = GazeTerminal(window: UUID(), session: 4, rect: CGRect(x: 0, y: 0, width: 10, height: 10))
        let other = GazeTerminal(window: tile.window, session: 5, rect: tile.rect)
        var dwell = GazeDwell()
        let start = Date(timeIntervalSince1970: 1_000)
        precondition(dwell.focus(tile, at: start) == nil)
        precondition(dwell.focus(tile, at: start.addingTimeInterval(0.2)) == nil)
        // A blink in the middle of the wait does not start over.
        precondition(dwell.focus(nil, at: start.addingTimeInterval(0.25)) == nil)
        precondition(dwell.focus(tile, at: start.addingTimeInterval(0.4))?.session == 4)
        precondition(dwell.focus(tile, at: start.addingTimeInterval(0.5)) == nil)
        precondition(dwell.focus(other, at: start.addingTimeInterval(0.6)) == nil)
        precondition(dwell.focus(other, at: start.addingTimeInterval(1.0))?.session == 5)
        precondition(dwell.focus(nil, at: start.addingTimeInterval(1.1)) == nil)
        precondition(dwell.armed?.session == 5)
        precondition(dwell.focus(nil, at: start.addingTimeInterval(1.5)) == nil)
        precondition(dwell.armed == nil)
    }

    static func smoother() {
        var smooth = GazeSmoother()
        precondition(smooth.add(CGPoint(x: 0, y: 0), jumpLimit: 100) == CGPoint(x: 0, y: 0))
        let eased = smooth.add(CGPoint(x: 10, y: 0), jumpLimit: 100)
        precondition(abs(eased.x - 4.2) < 0.001)
        let held = smooth.add(CGPoint(x: 1000, y: 0), jumpLimit: 100)
        precondition(abs(held.x - eased.x) < 0.001)
        let jumped = smooth.add(CGPoint(x: 1000, y: 0), jumpLimit: 100)
        precondition(jumped == CGPoint(x: 1000, y: 0))
        precondition(smooth.add(CGPoint(x: CGFloat.nan, y: 0), jumpLimit: 100) == jumped)
    }

    static func history() {
        var history = GazeHistory()
        let start = Date(timeIntervalSince1970: 5_000)
        history.add(GazeFeatures(pupilX: 0, pupilY: 0, yaw: 0, pitch: 0), at: start)
        precondition(history.median(at: start.addingTimeInterval(0.05)) == nil)
        history.add(GazeFeatures(pupilX: 0.2, pupilY: 1, yaw: 0.2, pitch: 1), at: start.addingTimeInterval(0.05))
        history.add(GazeFeatures(pupilX: 0.4, pupilY: -1, yaw: 0.4, pitch: -1), at: start.addingTimeInterval(0.1))
        let median = history.median(at: start.addingTimeInterval(0.1))
        precondition(median?.pupilX == 0.2 && median?.yaw == 0.2 && median?.pupilY == 0 && median?.pitch == 0)
    }
}
