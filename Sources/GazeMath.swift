import CoreGraphics
import Foundation

/// Where the eyes are, in millimeters. +x is the user's right (screen right), +y is up,
/// +z is toward the person. The camera itself is the origin. A front camera's image is not a
/// mirror, so image-right is converted to screen-left before it is stored here.
struct GazeEye: Equatable {
    var x, y, z: Double
    /// A person sitting about 55 cm back, with their eyes near the middle of a laptop screen.
    static let seated = GazeEye(x: 0, y: -100, z: 550)
}

/// What the camera measured, in screen directions. Pupil values are fractions of an eye width:
/// positive x is toward screen right and positive y is up. Yaw and pitch are radians, with the
/// same signs. The eye position lets the same look meet the screen correctly after the person
/// leans or the screen tilts. Calibration learns the gaze direction, not a fixed dot.
struct GazeFeatures: Equatable {
    var pupilX: Double
    var pupilY: Double
    var yaw: Double
    var pitch: Double
    var eyeX: Double = GazeEye.seated.x
    var eyeY: Double = GazeEye.seated.y
    var eyeZ: Double = GazeEye.seated.z

    var eye: GazeEye { GazeEye(x: eyeX, y: eyeY, z: eyeZ) }

    static func median(_ samples: [GazeFeatures]) -> GazeFeatures? {
        guard !samples.isEmpty else { return nil }
        func mid(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            let index = sorted.count / 2
            return sorted.count % 2 == 1 ? sorted[index] : (sorted[index - 1] + sorted[index]) / 2
        }
        return GazeFeatures(pupilX: mid(samples.map(\.pupilX)), pupilY: mid(samples.map(\.pupilY)),
                            yaw: mid(samples.map(\.yaw)), pitch: mid(samples.map(\.pitch)),
                            eyeX: mid(samples.map(\.eyeX)), eyeY: mid(samples.map(\.eyeY)), eyeZ: mid(samples.map(\.eyeZ)))
    }
}

/// The display as a plane attached to the camera, and the face as a point in front of it.
/// A laptop camera sits on the top edge and tilts with the screen, so a lid angle shows up
/// as the face moving in the image rather than as a separate measurement.
enum GazeGeometry {
    /// Typical laptop-camera horizontal field of view. Absolute distance scales with this;
    /// leaning in is measured from how far apart the eyes appear, so the field of view cancels there.
    static let horizontalFieldOfView = 78.0 * Double.pi / 180
    static let interocularMillimeters = 63.0

    static func millimeters(of displayID: UInt32) -> CGSize {
        let measured = CGDisplayScreenSize(displayID)
        if measured.width > 40, measured.height > 30 { return measured }
        return CGSize(width: 300, height: 190)
    }

    /// `midX` and `midY` are pixels with the origin at the top left. `separation` is the pixel distance between the eyes.
    static func eyePosition(midX: Double, midY: Double, separation: Double, imageWidth: Double, imageHeight: Double) -> GazeEye? {
        guard separation > 4, imageWidth > 2, imageHeight > 2 else { return nil }
        let focal = (imageWidth / 2) / tan(horizontalFieldOfView / 2)
        // Image-right is the user's left when the camera faces them.
        let eye = GazeEye(x: (imageWidth / 2 - midX) * interocularMillimeters / separation,
                          y: (imageHeight / 2 - midY) * interocularMillimeters / separation,
                          z: interocularMillimeters * focal / separation)
        guard eye.z.isFinite, eye.z > 80, eye.z < 2500, eye.x.isFinite, eye.y.isFinite else { return nil }
        return eye
    }

    static func angles(from eye: GazeEye, to fraction: CGPoint, screenMM: CGSize) -> (x: Double, y: Double)? {
        guard eye.z > 1, screenMM.width > 1, screenMM.height > 1 else { return nil }
        let screen = plane(fraction, screenMM: screenMM)
        return (atan2(screen.x - eye.x, eye.z), atan2(screen.y - eye.y, eye.z))
    }

    static func fraction(from eye: GazeEye, angles: (x: Double, y: Double), screenMM: CGSize) -> (x: Double, y: Double)? {
        guard eye.z > 1, screenMM.width > 1, screenMM.height > 1 else { return nil }
        let ax = min(max(angles.x, -1.2), 1.2)
        let ay = min(max(angles.y, -1.2), 1.2)
        let screenX = eye.x + eye.z * tan(ax)
        let screenY = eye.y + eye.z * tan(ay)
        let fx = screenX / Double(screenMM.width) + 0.5
        let fy = screenY / Double(screenMM.height) + 1
        guard fx.isFinite, fy.isFinite else { return nil }
        return (fx, fy)
    }

    /// Screen point in camera millimeters. The camera is the top center of the display; +y is up.
    private static func plane(_ fraction: CGPoint, screenMM: CGSize) -> (x: Double, y: Double) {
        ((Double(fraction.x) - 0.5) * Double(screenMM.width),
         (Double(fraction.y) - 1) * Double(screenMM.height))
    }
}

/// Recent frames, so a finished calibration hold uses the look at the end of it rather than one frame.
struct GazeHistory {
    private var samples: [(time: Date, features: GazeFeatures)] = []

    mutating func add(_ features: GazeFeatures, at time: Date) {
        samples.append((time, features))
        let keep = time.addingTimeInterval(-0.8)
        samples.removeAll { $0.time < keep }
    }

    func median(at time: Date) -> GazeFeatures? {
        let picked = samples.filter { time.timeIntervalSince($0.time) <= 0.7 }.map(\.features)
        guard picked.count >= 3 else { return nil }
        return GazeFeatures.median(picked)
    }

    mutating func reset() { samples.removeAll() }
}

/// Pupil position inside one eye. A nearly closed eye has no reliable pupil.
enum GazeEyes {
    /// The pupil landmark measured along and across the line between the eye corners, as a fraction of
    /// the eye width. Points are pixels with the origin at the top left; +x is image-right and +y is up.
    /// The lids follow the pupil up and down, so the corners are the reference, not the eyelid box.
    /// On a laptop camera the eye opening is only about 13 pixels tall, where searching for the darkest
    /// spot finds lashes and lid shadow instead of the pupil. The landmark stays steady there.
    static func offset(pupil: CGPoint, eye: [CGPoint]) -> CGPoint? {
        guard eye.count >= 4, let left = eye.min(by: { $0.x < $1.x }), let right = eye.max(by: { $0.x < $1.x }),
              let top = eye.map(\.y).min(), let bottom = eye.map(\.y).max() else { return nil }
        let width = hypot(right.x - left.x, right.y - left.y)
        // Looking down narrows the opening. A blink is flatter than this.
        guard width >= 6, (bottom - top) / width > 0.08 else { return nil }
        let along = CGVector(dx: (right.x - left.x) / width, dy: (right.y - left.y) / width)
        let dx = pupil.x - (left.x + right.x) / 2
        let dy = pupil.y - (left.y + right.y) / 2
        let offset = CGPoint(x: (dx * along.dx + dy * along.dy) / width, y: (dx * along.dy - dy * along.dx) / width)
        guard offset.x.isFinite, offset.y.isFinite, abs(offset.x) < 0.55, abs(offset.y) < 0.55 else { return nil }
        return offset
    }

    static func center(_ eye: [CGPoint]) -> CGPoint? {
        guard eye.count >= 4 else { return nil }
        let xs = eye.map(\.x), ys = eye.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return nil }
        return CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
    }

}

/// A visible terminal the look can land on. `rect` is in screen coordinates.
struct GazeTerminal: Equatable {
    var window: UUID
    var session: Int
    var rect: CGRect

    func same(as other: GazeTerminal) -> Bool { window == other.window && session == other.session }
}

enum GazePicker {
    /// How far past a border with another terminal the look must be before it can take focus.
    /// The terminal already chosen keeps the look until it leaves the tile.
    static let enterFraction: CGFloat = 0.12
    /// How far outside the terminals a look still counts, where no other terminal is on that side.
    /// The estimate often lands a little past the edge, and there is nothing else it could mean.
    static let reach: CGFloat = 80

    /// False when the look is well off the display, such as at the keyboard or another display.
    static func nearScreen(_ point: CGPoint, _ screen: CGRect) -> Bool {
        screen.insetBy(dx: -screen.width * 0.12, dy: -screen.height * 0.2).contains(point)
    }

    static func choose(_ point: CGPoint, among terminals: [GazeTerminal], staying: GazeTerminal?) -> GazeTerminal? {
        let candidates = terminals.filter { area($0, among: terminals, inset: enterFraction).contains(point) }
        let entered = candidates.first { $0.rect.contains(point) } ?? candidates.first
        if let staying, let live = terminals.first(where: { $0.same(as: staying) }),
           area(live, among: terminals, inset: 0).contains(point) {
            if let entered, !entered.same(as: live),
               let enteredIndex = terminals.firstIndex(where: { $0.same(as: entered) }),
               let liveIndex = terminals.firstIndex(where: { $0.same(as: staying) }),
               enteredIndex < liveIndex || !live.rect.contains(point) && entered.rect.contains(point) {
                return entered
            }
            return live
        }
        return entered
    }

    /// The tile, pulled in by `inset` on sides that face another terminal and let out by `reach` on the others.
    static func area(_ terminal: GazeTerminal, among terminals: [GazeTerminal], inset: CGFloat) -> CGRect {
        let rect = terminal.rect
        let others = terminals.filter { !$0.same(as: terminal) }.map(\.rect)
        let beside = others.filter { $0.minY < rect.maxY && $0.maxY > rect.minY }
        let stacked = others.filter { $0.minX < rect.maxX && $0.maxX > rect.minX }
        func edge(_ shared: Bool, _ length: CGFloat) -> CGFloat {
            guard shared else { return -reach }
            return length * (1 - 2 * inset) >= 24 ? length * inset : 0
        }
        let left = edge(beside.contains { $0.maxX <= rect.minX + 1 }, rect.width)
        let right = edge(beside.contains { $0.minX >= rect.maxX - 1 }, rect.width)
        let bottom = edge(stacked.contains { $0.maxY <= rect.minY + 1 }, rect.height)
        let top = edge(stacked.contains { $0.minY >= rect.maxY - 1 }, rect.height)
        return CGRect(x: rect.minX + left, y: rect.minY + bottom,
                      width: rect.width - left - right, height: rect.height - bottom - top)
    }
}

/// Focuses once the same terminal has been looked at long enough, and not again until the look moves on.
struct GazeDwell {
    private(set) var armed: GazeTerminal?
    private var since: Date?
    private var missed: Date?
    private var committed = false
    var interval: TimeInterval = 0.36
    /// Blinks and a missed frame should not restart the wait.
    var gap: TimeInterval = 0.35

    mutating func reset() {
        armed = nil
        since = nil
        missed = nil
        committed = false
    }

    /// Restarts the wait without dropping the terminal being looked at.
    mutating func postpone(until now: Date) {
        since = now
        missed = nil
    }

    mutating func focus(_ looking: GazeTerminal?, at now: Date) -> GazeTerminal? {
        guard let looking else {
            if missed == nil { missed = now }
            if let missed, now.timeIntervalSince(missed) > gap { reset() }
            return nil
        }
        missed = nil
        if let armed, armed.same(as: looking) {
            self.armed = looking
            guard !committed, let since, now.timeIntervalSince(since) >= interval else { return nil }
            committed = true
            return looking
        }
        armed = looking
        since = now
        committed = false
        return nil
    }
}

/// Smooths the estimate and ignores a one-frame spike. Two agreeing frames are a real look.
struct GazeSmoother {
    private var point: CGPoint?
    private var pending: CGPoint?
    var alpha: CGFloat = 0.42

    mutating func add(_ raw: CGPoint, jumpLimit: CGFloat) -> CGPoint {
        guard raw.x.isFinite, raw.y.isFinite else { return point ?? .zero }
        guard let point else {
            self.point = raw
            return raw
        }
        if hypot(raw.x - point.x, raw.y - point.y) > jumpLimit {
            if let pending, hypot(raw.x - pending.x, raw.y - pending.y) <= jumpLimit * 0.35 {
                self.point = raw
                self.pending = nil
                return raw
            }
            self.pending = raw
            return point
        }
        self.pending = nil
        let next = CGPoint(x: point.x + (raw.x - point.x) * alpha, y: point.y + (raw.y - point.y) * alpha)
        self.point = next
        return next
    }

    mutating func reset() {
        point = nil
        pending = nil
    }
}

/// Fills while the look stays steady on a calibration circle, and finishes after three seconds.
/// Leaving starts over. A look too close to the previous circle stays blocked until the look
/// leaves, so waiting in place cannot save it.
struct GazeHold {
    struct Outcome: Equatable {
        var progress: Double
        var complete: Bool
        var blocked: Bool
    }

    static let radius: CGFloat = 70
    static let duration: TimeInterval = 3
    private var since: Date?
    private var waitingToLeave = false

    mutating func reset() {
        since = nil
        waitingToLeave = false
    }

    /// One fixation. The band is wider than the
    /// noise and narrower than a glance from the center to an edge. The kept sample is the median
    /// at the end of the hold.
    static func settled(_ current: GazeFeatures, near anchor: GazeFeatures) -> Bool {
        let pupil = hypot(current.pupilX - anchor.pupilX, current.pupilY - anchor.pupilY)
        let head = hypot(current.yaw - anchor.yaw, current.pitch - anchor.pitch)
        return pupil < 0.03 && head < 0.12
    }

    mutating func update(inside: Bool, at time: Date, reject: Bool) -> Outcome {
        guard inside else {
            since = nil
            waitingToLeave = false
            return Outcome(progress: 0, complete: false, blocked: false)
        }
        if reject || waitingToLeave {
            since = nil
            waitingToLeave = true
            return Outcome(progress: 0, complete: false, blocked: true)
        }
        if since == nil { since = time }
        let elapsed = time.timeIntervalSince(since ?? time)
        if elapsed >= Self.duration {
            return Outcome(progress: 1, complete: true, blocked: false)
        }
        return Outcome(progress: elapsed / Self.duration, complete: false, blocked: false)
    }
}

/// Maps eye measurements to a display. Stored after the five-circle calibration.
struct GazeCalibration: Codable, Equatable {
    /// Version 6 takes the pupil from the face landmarks instead of the darkest spot in the eye.
    /// Version 5 reads the head's yaw and pitch, which were always 0 before. Version 4 measures vertical gaze from the eye corners. Version 3 used the eyelid box,
    /// which follows the iris, so up and down looked the same as the center.
    static let currentVersion = 6
    /// Circles the user looks at, as fractions of the display. Origin is the bottom left, matching AppKit.
    /// The recorded point is the circle's center. Every pass records a steady look at that circle.
    static let steps: [(title: String, point: CGPoint)] = [
        ("Look at the circle", CGPoint(x: 0.50, y: 0.50)),
        ("Look at the circle on the left", CGPoint(x: 0.08, y: 0.50)),
        ("Look at the circle on the right", CGPoint(x: 0.92, y: 0.50)),
        ("Look at the circle above", CGPoint(x: 0.50, y: 0.86)),
        ("Look at the circle below", CGPoint(x: 0.50, y: 0.14)),
    ]

    var version: Int
    var displayID: UInt32
    var x0, xPupil, xYaw: Double
    var y0, yPupil, yPitch: Double

    /// Gaze direction in radians, in the camera frame. Where it meets the display depends on where the eyes are.
    func direction(_ features: GazeFeatures) -> (x: Double, y: Double) {
        (x0 + xPupil * features.pupilX + xYaw * features.yaw,
         y0 + yPupil * features.pupilY + yPitch * features.pitch)
    }

    func point(_ features: GazeFeatures, on frame: CGRect, screenMM: CGSize) -> CGPoint {
        let direction = direction(features)
        let fraction = GazeGeometry.fraction(from: features.eye, angles: direction, screenMM: screenMM) ?? (x: 0.5, y: 0.5)
        return CGPoint(x: frame.minX + CGFloat(fraction.x) * frame.width,
                       y: frame.minY + CGFloat(fraction.y) * frame.height)
    }

    /// Fits the direction of the look. Pupil shift and head yaw are nearly the same motion,
    /// so the features are scaled before a small ridge, or an eye-only look flattens out.
    /// Each dot is the direction from where the eyes were at that moment to that point on
    /// the display, so a lean or a tilted screen is not baked into the direction.
    static func fit(_ samples: [(features: GazeFeatures, point: CGPoint)], displayID: UInt32, frame: CGRect, screenMM: CGSize) -> GazeCalibration? {
        guard samples.count >= steps.count, frame.width > 1, frame.height > 1, screenMM.width > 1, screenMM.height > 1 else { return nil }
        // Up and down move the pupil about a third as far as left and right. One scale for both would
        // let the ridge flatten the vertical direction.
        let pupilScaleX = 0.05
        let pupilScaleY = 0.015
        let angleScale = 0.25
        var targetX: [Double] = []
        var targetY: [Double] = []
        var targetAX: [Double] = []
        var targetAY: [Double] = []
        for sample in samples {
            let fraction = CGPoint(x: (sample.point.x - frame.minX) / frame.width,
                                   y: (sample.point.y - frame.minY) / frame.height)
            guard let angles = GazeGeometry.angles(from: sample.features.eye, to: fraction, screenMM: screenMM) else { return nil }
            targetX.append(Double(fraction.x))
            targetY.append(Double(fraction.y))
            targetAX.append(angles.x)
            targetAY.append(angles.y)
        }
        let rowsX = samples.map { [1.0, $0.features.pupilX / pupilScaleX, $0.features.yaw / angleScale] }
        let rowsY = samples.map { [1.0, $0.features.pupilY / pupilScaleY, $0.features.pitch / angleScale] }
        guard let x = GazeFit.solve(rowsX, targetAX, ridge: 0.05),
              let y = GazeFit.solve(rowsY, targetAY, ridge: 0.05) else { return nil }
        let fit = GazeCalibration(version: currentVersion, displayID: displayID,
                                  x0: x[0], xPupil: x[1] / pupilScaleX, xYaw: x[2] / angleScale,
                                  y0: y[0], yPupil: y[1] / pupilScaleY, yPitch: y[2] / angleScale)
        let weights = [fit.xPupil, fit.xYaw, fit.yPupil, fit.yPitch]
        guard weights.allSatisfy({ $0.isFinite && abs($0) < 40 }), fit.x0.isFinite, fit.y0.isFinite else { return nil }
        let predicted = samples.map { sample -> (x: Double, y: Double) in
            let direction = fit.direction(sample.features)
            return GazeGeometry.fraction(from: sample.features.eye, angles: direction, screenMM: screenMM) ?? (x: 0.5, y: 0.5)
        }
        let left = extreme(targetX, largest: false)
        let right = extreme(targetX, largest: true)
        let down = extreme(targetY, largest: false)
        let up = extreme(targetY, largest: true)
        let maxError = zip(predicted, zip(targetX, targetY)).reduce(0.0) { error, item in
            max(error, abs(item.0.x - item.1.0), abs(item.0.y - item.1.1))
        }
        // The outermost looks have to land apart on the display. One noisy dot should not
        // throw out a mapping that can still choose a terminal.
        guard predicted[right].x - predicted[left].x > 0.15,
              predicted[up].y - predicted[down].y > 0.08,
              maxError < 0.35 else { return nil }
        return fit
    }

    /// How far the look has moved from the center sample toward one circle.
    enum Aim: Equatable {
        /// Far enough the right way, or this circle is the center.
        case ready
        /// Not the opposite way, but not far enough to count.
        case short
        /// The eyes are clearly toward the opposite side.
        case away
    }

    /// Measured on a laptop camera, the pupil moves about 0.05 of the eye width to the left or right
    /// edge of the screen and 0.011 to 0.017 to the top or bottom, with 0.006 and 0.004 of noise in a
    /// single frame. These bars sit between the two. The opposite direction still does not count.
    static func aim(_ current: GazeFeatures, at fraction: CGPoint, from center: GazeFeatures) -> Aim {
        func axis(_ delta: Double, _ pupil: Double, _ head: Double, far: Double, other: Double, headFar: Double) -> Aim {
            if abs(delta) < 0.1 { return .ready }
            let sameEyes = delta > 0 ? pupil > far : pupil < -far
            let sameHead = delta > 0 ? head > headFar : head < -headFar
            let eyesOtherWay = delta > 0 ? pupil < -other : pupil > other
            if sameEyes || (sameHead && !eyesOtherWay) { return .ready }
            if eyesOtherWay { return .away }
            return .short
        }
        // Up and down move the pupil less than left and right, so that axis accepts a smaller shift.
        let horizontal = axis(Double(fraction.x) - 0.5, current.pupilX - center.pupilX, current.yaw - center.yaw,
                              far: 0.02, other: 0.02, headFar: 0.06)
        let vertical = axis(Double(fraction.y) - 0.5, current.pupilY - center.pupilY, current.pitch - center.pitch,
                            far: 0.006, other: 0.008, headFar: 0.04)
        if horizontal == .away || vertical == .away { return .away }
        if horizontal == .short || vertical == .short { return .short }
        return .ready
    }

    static func aimed(_ current: GazeFeatures, at fraction: CGPoint, from center: GazeFeatures) -> Bool {
        aim(current, at: fraction, from: center) == .ready
    }

    /// A calibration circle counts only when the look has left the previous one.
    /// A twitch of camera noise must not be recorded as a new look.
    static func changedEnough(_ current: GazeFeatures, from previous: GazeFeatures) -> Bool {
        let head = hypot(current.yaw - previous.yaw, current.pitch - previous.pitch)
        return abs(current.pupilX - previous.pupilX) >= 0.015 || abs(current.pupilY - previous.pupilY) >= 0.006 || head >= 0.06
    }

    /// True when the camera saw the eyes or the head change across the circles.
    static func eyesMoved(_ samples: [(features: GazeFeatures, point: CGPoint)]) -> Bool {
        func span(_ values: [Double]) -> Double {
            guard let low = values.min(), let high = values.max() else { return 0 }
            return high - low
        }
        let features = samples.map(\.features)
        return span(features.map(\.pupilX)) > 0.025 || span(features.map(\.pupilY)) > 0.012
            || span(features.map(\.yaw)) > 0.06 || span(features.map(\.pitch)) > 0.06
    }

    private static func extreme(_ values: [Double], largest: Bool) -> Int {
        values.indices.reduce(0) { best, index in
            (largest ? values[index] > values[best] : values[index] < values[best]) ? index : best
        }
    }
}

enum GazeFit {
    static func solve(_ rows: [[Double]], _ targets: [Double], ridge: Double) -> [Double]? {
        let n = rows.first?.count ?? 0
        guard n > 0, rows.count >= n, targets.count == rows.count, rows.allSatisfy({ $0.count == n }) else { return nil }
        var normal = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        var vector = Array(repeating: 0.0, count: n)
        for (row, target) in zip(rows, targets) {
            for i in 0..<n {
                vector[i] += row[i] * target
                for j in 0..<n { normal[i][j] += row[i] * row[j] }
            }
        }
        for i in 1..<n { normal[i][i] += ridge }
        for col in 0..<n {
            var pivot = col
            for row in (col + 1)..<n where abs(normal[row][col]) > abs(normal[pivot][col]) { pivot = row }
            if abs(normal[pivot][col]) < 1e-8 { return nil }
            if pivot != col {
                normal.swapAt(col, pivot)
                vector.swapAt(col, pivot)
            }
            let scale = normal[col][col]
            for j in col..<n { normal[col][j] /= scale }
            vector[col] /= scale
            for row in 0..<n where row != col {
                let factor = normal[row][col]
                if factor == 0 { continue }
                for j in col..<n { normal[row][j] -= factor * normal[col][j] }
                vector[row] -= factor * vector[col]
            }
        }
        return vector
    }
}
