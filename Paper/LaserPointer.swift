import AppKit

enum LaserPointerStyle {
    static let lifetime: TimeInterval = 1.8
    static let width: CGFloat = 2.88
    static let haloRadius: CGFloat = 2.2
    static let color = NSColor(srgbRed: 0.96, green: 0.14, blue: 0.19, alpha: 1)
    static let haloLayers: [(width: CGFloat, color: CGColor)] = {
        let opacities: [CGFloat] = [0.05, 0.08, 0.11, 0.15, 0.20, 0.25]
        return opacities.enumerated().map { index, opacity in
            let reach = haloRadius * CGFloat(opacities.count - index) / CGFloat(opacities.count)
            return (width + 2 * reach, color.withAlphaComponent(opacity).cgColor)
        }
    }()
    static let cursor: NSCursor = {
        let size = CGSize(width: 10, height: 10)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1.8, dy: 1.8)).fill()
            return true
        }
        return NSCursor(image: image, hotSpot: CGPoint(x: 5, y: 5))
    }()
}

struct LaserTrail {
    struct Stroke {
        var points: [CGPoint]
        var lastPointTime: TimeInterval
        var expiresAt: TimeInterval { lastPointTime + LaserPointerStyle.lifetime }
    }

    private(set) var strokes: [Stroke] = []
    private var isContinuing = false

    var nextExpiration: TimeInterval? { strokes.first?.expiresAt }

    @discardableResult
    mutating func add(_ point: CGPoint, at time: TimeInterval) -> Bool {
        if isContinuing, let last = strokes.indices.last {
            guard strokes[last].points.last != point else { return false }
            strokes[last].points.append(point)
            strokes[last].lastPointTime = time
        } else {
            strokes.append(Stroke(points: [point], lastPointTime: time))
        }
        isContinuing = true
        return true
    }

    mutating func breakStroke() { isContinuing = false }

    @discardableResult
    mutating func expire(at time: TimeInterval) -> Bool {
        let previousCount = strokes.count
        strokes.removeAll { $0.expiresAt <= time }
        if strokes.isEmpty { isContinuing = false }
        return previousCount != strokes.count
    }
}

final class LaserPointerOverlay: NSView {
    private var trail = LaserTrail()
    private var timer: Timer?
    private var isDrawing = false
    private var lastInputPoint: CGPoint?

    override init(frame frameRect: CGRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func begin(at point: CGPoint) {
        trail.breakStroke()
        lastInputPoint = nil
        isDrawing = true
        drag(to: point)
    }

    func drag(to point: CGPoint?) {
        guard isDrawing else { return }
        guard lastInputPoint != point else { return }
        lastInputPoint = point
        guard let point else { trail.breakStroke(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let expired = trail.expire(at: now)
        if trail.add(point, at: now) || expired { needsDisplay = true }
        scheduleExpiration()
    }

    func end(at point: CGPoint? = nil) {
        drag(to: point)
        trail.breakStroke()
        isDrawing = false
        lastInputPoint = nil
    }

    func clear() {
        guard isDrawing || timer != nil else { return }
        trail = LaserTrail()
        isDrawing = false
        lastInputPoint = nil
        stopTimer()
        needsDisplay = true
    }

    private func scheduleExpiration() {
        guard timer == nil, let deadline = trail.nextExpiration else { return }
        let refresh = Timer(timeInterval: max(0.001, deadline - ProcessInfo.processInfo.systemUptime),
                            repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.timer = nil
                if self.trail.expire(at: ProcessInfo.processInfo.systemUptime) {
                    self.needsDisplay = true
                }
                self.scheduleExpiration()
            }
        }
        RunLoop.main.add(refresh, forMode: .common)
        timer = refresh
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { clear() }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !trail.strokes.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let now = ProcessInfo.processInfo.systemUptime
        let layers = LaserPointerStyle.haloLayers + [(LaserPointerStyle.width, LaserPointerStyle.color.cgColor)]
        for stroke in trail.strokes where stroke.expiresAt > now {
            let points = stroke.points
            guard let first = points.first else { continue }
            if points.count == 1 {
                for (width, color) in layers {
                    context.setFillColor(color)
                    context.fillEllipse(in: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width))
                }
            } else {
                let path = CGMutablePath()
                path.addLines(between: points)
                for (width, color) in layers {
                    context.setStrokeColor(color)
                    context.setLineWidth(width)
                    context.addPath(path)
                    context.strokePath()
                }
            }
        }
    }
}
