//
//  ViewportGestureController.swift
//  openshape3d
//
//  Owns all viewport gesture recognizers and routes them. Navigation rules
//  (Shapr3D conventions):
//  - Two-finger pan and pinch ALWAYS navigate, in every mode.
//  - One-finger (finger, not Pencil) drag: mode-dependent; orbit by default.
//  - Pencil never orbits — it draws (sketch mode) or precision-selects.
//    Pencil drags reach the delegate (sketch strokes, pulls); if unclaimed
//    they do nothing rather than falling back to orbit.
//

import Foundation
import UIKit
import MetalKit

@MainActor
protocol ViewportGestureDelegate: AnyObject {
    func gestureTapped(at point: CGPoint)
    /// A tap with Shift held or not (Selection Extension, spec §8.1).
    func gestureTapped(at point: CGPoint, shift: Bool)
    func gestureDoubleTapped(at point: CGPoint)
    /// Whether a mouse or trackpad click may act at once instead of waiting
    /// to see if a second click follows. False while a double-click has a
    /// meaning of its own that a first click would spoil (sketching: it ends
    /// a line or a spline without placing a point).
    func gestureAllowsImmediateClick() -> Bool
    /// Offered the one-finger drag at `.began`. Return true to claim it
    /// (gizmo drag, sketch stroke); false lets the camera orbit. `isPencil`
    /// distinguishes an Apple Pencil stroke from a finger so sketch mode can
    /// route drawing to the Pencil and navigation to the finger (Shapr3D).
    func gestureDragBegan(at point: CGPoint, isPencil: Bool) -> Bool
    func gestureDragChanged(at point: CGPoint)
    func gestureDragEnded(at point: CGPoint)
    /// Long-press (plan §B13, spec §8.3): Select Through popup listing every
    /// body under the point through depth.
    func gestureLongPressed(at point: CGPoint)
    /// Pointer / Apple-Pencil hover moved to `point` (no touch down). Drives
    /// tap-built Line/Rectangle/Arc previews. `nil` point = hover ended.
    func gestureHovered(at point: CGPoint?)
    /// The Apple Pencil's double-tap (or squeeze) gesture fired.
    func gesturePencilDoubleTapped()
}

final class ViewportGestureController: NSObject {
    weak var view: MTKView?
    weak var renderer: Renderer?
    weak var delegate: ViewportGestureDelegate?

    /// Fired whenever a navigation gesture moved the camera (orbit/pan/zoom).
    var cameraChanged: (() -> Void)?

    private var lastPanLocation: CGPoint = .zero
    private var lastTwoFingerLocation: CGPoint = .zero
    private weak var orbitRecognizer: UIPanGestureRecognizer?
    /// Set in shouldReceive: the one-finger drag is being driven by the Pencil.
    private var orbitTouchIsPencil = false
    /// Where the one-finger touch actually LANDED, captured in shouldReceive
    /// before the pan recognizer has moved its threshold. See `handleOrbit`.
    private var orbitTouchDown: CGPoint?

    func attach(to view: MTKView, renderer: Renderer) {
        self.view = view
        self.renderer = renderer

        let orbit = UIPanGestureRecognizer(target: self, action: #selector(handleOrbit(_:)))
        orbit.minimumNumberOfTouches = 1
        orbit.maximumNumberOfTouches = 1
        orbit.allowedTouchTypes = [
            NSNumber(value: UITouch.TouchType.direct.rawValue),
            NSNumber(value: UITouch.TouchType.pencil.rawValue),
        ]
        orbit.delegate = self
        orbitRecognizer = orbit
        view.addGestureRecognizer(orbit)

        let twoFingerPan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2
        twoFingerPan.delegate = self
        view.addGestureRecognizer(twoFingerPan)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = self
        view.addGestureRecognizer(pinch)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = self
        doubleTapRecognizer = doubleTap
        view.addGestureRecognizer(doubleTap)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.require(toFail: doubleTap)
        tap.delegate = self
        tapRecognizer = tap
        view.addGestureRecognizer(tap)

        // A mouse or trackpad click (the Mac, an iPad with a pointer). The
        // tap above waits out the double-click interval before it acts —
        // half a second in which nothing happens (#170: 0.6–0.8 s from
        // releasing the button to the face lighting up). This one acts on
        // the click itself and reads a second click as the double-click.
        let click = UITapGestureRecognizer(target: self, action: #selector(handleClick(_:)))
        // On the Mac every touch is the pointer, whichever type the system
        // reports it as (that depends on UIApplicationSupportsIndirectInputEvents).
        click.allowedTouchTypes = Self.everyTouchIsAPointer
            ? [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue),
               NSNumber(value: UITouch.TouchType.direct.rawValue)]
            : [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        click.delegate = self
        clickRecognizer = click
        view.addGestureRecognizer(click)

        // Long-press = Select Through (spec §8.3). A held-still touch fires
        // before the pan's movement threshold, so drags stay unaffected.
        let longPress = UILongPressGestureRecognizer(
            target: self, action: #selector(handleLongPress(_:))
        )
        view.addGestureRecognizer(longPress)

        // Pointer / Pencil hover: tap-built Line/Rectangle/Arc previews
        // (trackpad, mouse, or M2+ Pencil hover). Touch-only devices simply
        // never fire it — tap-to-place still works without a preview.
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:)))
        view.addGestureRecognizer(hover)

        // Mouse wheel (discrete scroll) zooms, honouring Settings ▸ Reverse
        // Scroll Direction; a trackpad's two-finger scroll (continuous) pans,
        // like two fingers on the glass. Neither takes touches.
        let wheel = UIPanGestureRecognizer(target: self, action: #selector(handleWheel(_:)))
        wheel.allowedScrollTypesMask = .discrete
        wheel.maximumNumberOfTouches = 0
        view.addGestureRecognizer(wheel)
        let scrollPan = UIPanGestureRecognizer(target: self, action: #selector(handleScrollPan(_:)))
        scrollPan.allowedScrollTypesMask = .continuous
        scrollPan.maximumNumberOfTouches = 0
        view.addGestureRecognizer(scrollPan)

        // Right / middle mouse drags navigate per Settings ▸ Navigation Preset.
        // Pan recognizers can't require a button, so this one reads the
        // buttons as it begins and steps aside for a primary-button drag.
        let mouseDrag = UIPanGestureRecognizer(target: self, action: #selector(handleMouseNavigation(_:)))
        mouseDrag.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        view.addGestureRecognizer(mouseDrag)

        // Apple Pencil double-tap / squeeze (Pencil 2 / Pro): a quick undo, the
        // Shapr3D-style "fix that" shortcut without reaching for the toolbar.
        let pencil = UIPencilInteraction()
        pencil.delegate = self
        view.addInteraction(pencil)
    }

    private func redraw() {
        view?.setNeedsDisplay()
    }

    // MARK: - Interactive (continuous) rendering

    /// The viewport renders on-demand (paused + setNeedsDisplay) when idle, but
    /// that adds a frame-plus of input-to-photon latency that reads as a
    /// "sluggish" drag. While any gesture is live we un-pause the view so it
    /// renders every display refresh; a depth counter keeps it un-paused until
    /// the LAST overlapping gesture ends (pinch + two-finger pan overlap).
    ///
    /// While un-paused the view must NOT also redraw on `setNeedsDisplay`
    /// (#139). Every input step calls it, and with both switches on each of
    /// those drew a second frame inside the same refresh: the display link's
    /// draw and Core Animation's. The extra one waits in
    /// `MTKView.currentDrawable` for a free drawable — sampled on an
    /// extrude-arrow drag, 42 % of the main thread's time, which is what made
    /// the drag sticky (inputs handled 100–700 ms late). The display link
    /// already shows the newest state every refresh, so those requests are
    /// simply dropped until the gesture ends.
    private var interactiveDepth = 0
    private func beginInteractive() {
        interactiveDepth += 1
        if interactiveDepth == 1 {
            view?.enableSetNeedsDisplay = false
            view?.isPaused = false
        }
    }
    private func endInteractive() {
        interactiveDepth = max(0, interactiveDepth - 1)
        if interactiveDepth == 0 {
            view?.isPaused = true
            view?.enableSetNeedsDisplay = true
            view?.setNeedsDisplay()   // one settled frame after the gesture
        }
    }

    // MARK: - Handlers

    private var dragClaimed = false

    @objc private func handleOrbit(_ gesture: UIPanGestureRecognizer) {
        guard let view, let renderer else { return }
        let location = gesture.location(in: view)
        switch gesture.state {
        case .began:
            beginInteractive()
            // A pan recognizer begins only after the finger has travelled its
            // ~10 pt threshold, and `location` is where the finger is THEN —
            // so every sketch stroke used to anchor up to 10 pt (0.7 mm at a
            // part-sized zoom, several mm zoomed out) away from the point the
            // user actually touched: a circle's centre, a rectangle's first
            // corner, a line's start all drifted in the direction of the drag.
            // `translation` is the movement since touch-down, so subtracting
            // it recovers the touch-down point exactly. The first `.changed`
            // then carries the finger from there to wherever it is now.
            // `translation` should recover that point, but on the simulator's
            // injected touches it read zero at `.began` (the circle still
            // landed 1 mm downstream), so the touch-down captured by
            // `shouldReceive` is the primary source and the subtraction the
            // fallback.
            let translation = gesture.translation(in: view)
            let start = orbitTouchDown
                ?? CGPoint(x: location.x - translation.x, y: location.y - translation.y)
            orbitTouchDown = nil
            lastPanLocation = start
            dragClaimed = delegate?.gestureDragBegan(at: start, isPencil: orbitTouchIsPencil) ?? false
            if dragClaimed, start != location {
                delegate?.gestureDragChanged(at: location)
                redraw()
            }
        case .changed:
            if dragClaimed {
                delegate?.gestureDragChanged(at: location)
                redraw()
            } else if orbitTouchIsPencil {
                // Pencil never orbits (spec §7.1) — unclaimed pencil drags
                // are dropped instead of moving the camera.
            } else {
                let delta = CGSize(
                    width: location.x - lastPanLocation.x,
                    height: location.y - lastPanLocation.y
                )
                lastPanLocation = location
                renderer.camera.orbit(deltaPixels: delta, viewportSize: view.bounds.size)
                redraw()
                cameraChanged?()
            }
        case .ended, .cancelled, .failed:
            if dragClaimed {
                delegate?.gestureDragEnded(at: location)
                dragClaimed = false
                redraw()
            }
            endInteractive()
        default:
            break
        }
    }

    /// How many fingers the two-finger pan had at its last update.
    private var twoFingerTouchCount = 0

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let view, let renderer else { return }
        let location = gesture.location(in: view)
        switch gesture.state {
        case .began:
            beginInteractive()
            lastTwoFingerLocation = location
            twoFingerTouchCount = gesture.numberOfTouches
        case .changed:
            // The location is the middle of the touches, so it jumps by half
            // the distance between the fingers when one lifts before the
            // other. That jump is not a pan: start again from the new point
            // (reported from the field as the view moving out of place when
            // a two-finger scroll or a pinch ends).
            guard gesture.numberOfTouches == twoFingerTouchCount else {
                twoFingerTouchCount = gesture.numberOfTouches
                lastTwoFingerLocation = location
                return
            }
            let delta = CGSize(
                width: location.x - lastTwoFingerLocation.x,
                height: location.y - lastTwoFingerLocation.y
            )
            lastTwoFingerLocation = location
            renderer.camera.pan(deltaPixels: delta, viewportSize: view.bounds.size)
            redraw()
            cameraChanged?()
        case .ended, .cancelled, .failed:
            endInteractive()
        default:
            break
        }
    }

    // MARK: Mouse wheel, trackpad scroll, mouse-button navigation

    private var lastScrollTranslation: CGPoint = .zero
    private var mouseNavigationAction: NavigationPreset.Action = .pan
    private var mouseNavigating = false

    @objc private func handleWheel(_ gesture: UIPanGestureRecognizer) {
        guard let view, let renderer else { return }
        let translation = gesture.translation(in: view)
        switch gesture.state {
        case .began:
            lastScrollTranslation = translation
        case .changed:
            let dy = translation.y - lastScrollTranslation.y
            lastScrollTranslation = translation
            let direction: CGFloat = AppSettings.shared.reverseZoom ? -1 : 1
            // Toward the pointer, as every desktop CAD wheel does.
            renderer.camera.zoom(
                scale: Float(exp(dy * 0.01 * direction)),
                keeping: offsetFromViewCentre(gesture.location(in: view), in: view, renderer: renderer),
                viewportSize: view.bounds.size)
            redraw()
            cameraChanged?()
        default:
            break
        }
    }

    @objc private func handleScrollPan(_ gesture: UIPanGestureRecognizer) {
        guard let view, let renderer else { return }
        let translation = gesture.translation(in: view)
        switch gesture.state {
        case .began:
            beginInteractive()
            lastScrollTranslation = translation
        case .changed:
            let delta = CGSize(width: translation.x - lastScrollTranslation.x,
                               height: translation.y - lastScrollTranslation.y)
            lastScrollTranslation = translation
            renderer.camera.pan(deltaPixels: delta, viewportSize: view.bounds.size)
            redraw()
            cameraChanged?()
        case .ended, .cancelled, .failed:
            endInteractive()
        default:
            break
        }
    }

    @objc private func handleMouseNavigation(_ gesture: UIPanGestureRecognizer) {
        guard let view, let renderer else { return }
        let location = gesture.location(in: view)
        switch gesture.state {
        case .began:
            let mask = gesture.buttonMask
            let button: NavigationPreset.Button
            if mask.contains(.secondary) {
                button = .secondary
            } else if mask.contains(.button(3)) {
                button = .middle
            } else {
                // A primary-button drag draws, picks or orbits elsewhere.
                gesture.isEnabled = false
                gesture.isEnabled = true
                return
            }
            beginInteractive()
            mouseNavigating = true
            lastTwoFingerLocation = location
            mouseNavigationAction = AppSettings.shared.navigationPreset.action(
                for: button,
                shift: gesture.modifierFlags.contains(.shift),
                control: gesture.modifierFlags.contains(.control))
        case .changed:
            guard mouseNavigating else { return }
            let delta = CGSize(width: location.x - lastTwoFingerLocation.x,
                               height: location.y - lastTwoFingerLocation.y)
            lastTwoFingerLocation = location
            switch mouseNavigationAction {
            case .orbit: renderer.camera.orbit(deltaPixels: delta, viewportSize: view.bounds.size)
            case .pan: renderer.camera.pan(deltaPixels: delta, viewportSize: view.bounds.size)
            }
            redraw()
            cameraChanged?()
        case .ended, .cancelled, .failed:
            guard mouseNavigating else { return }
            mouseNavigating = false
            endInteractive()
        default:
            break
        }
    }

    /// `point` measured from the centre of the visible view (the projection
    /// is centred on the strip the panels leave free).
    private func offsetFromViewCentre(_ point: CGPoint, in view: UIView, renderer: Renderer) -> CGSize {
        let size = view.bounds.size
        let centre = CGPoint(x: size.width / 2 * (1 + CGFloat(renderer.centerOffset.x)),
                             y: size.height / 2 * (1 - CGFloat(renderer.centerOffset.y)))
        return CGSize(width: point.x - centre.x, height: point.y - centre.y)
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        guard let view, let renderer else { return }
        switch gesture.state {
        case .began:
            beginInteractive()
        case .changed:
            // Zoom about the point between the fingers, so what is under them
            // stays under them. Zooming about the middle of the view made the
            // model slide away from an off-centre pinch (reported from the
            // field as the model moving down the screen, and as the camera
            // jumping to another part of the model). With one finger left the
            // "point between" is that finger: zoom about the centre then.
            if gesture.numberOfTouches != 1 {
                renderer.camera.zoom(
                    scale: Float(gesture.scale),
                    keeping: offsetFromViewCentre(gesture.location(in: view), in: view, renderer: renderer),
                    viewportSize: view.bounds.size)
            } else {
                renderer.camera.zoom(scale: Float(gesture.scale))
            }
            gesture.scale = 1
            redraw()
            cameraChanged?()
        case .ended, .cancelled, .failed:
            endInteractive()
        default:
            break
        }
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let view else { return }
        // Shift-click (Selection Extension, spec §8.1) — a hardware keyboard
        // or the Mac; a bare finger tap never carries it.
        delegate?.gestureTapped(at: gesture.location(in: view),
                                shift: gesture.modifierFlags.contains(.shift))
    }

    private weak var tapRecognizer: UITapGestureRecognizer?
    private weak var doubleTapRecognizer: UITapGestureRecognizer?
    private weak var clickRecognizer: UITapGestureRecognizer?
    /// Set in shouldReceive: the touch the tap recognizers are looking at
    /// comes from a mouse or trackpad.
    private var tapTouchIsPointer = false
    private var lastClick: (time: TimeInterval, point: CGPoint)?
    private static let everyTouchIsAPointer = ProcessInfo.processInfo.isMacCatalystApp
    /// The system's default double-click interval, and how far the pointer
    /// may wander between the two clicks.
    static let doubleClickInterval: TimeInterval = 0.5
    static let doubleClickSlop: CGFloat = 6

    /// Whether a click at `point`, `time` is the second of a double-click
    /// that began with `last`.
    static func isDoubleClick(last: (time: TimeInterval, point: CGPoint)?,
                              time: TimeInterval, point: CGPoint) -> Bool {
        guard let last else { return false }
        return time - last.time <= doubleClickInterval
            && abs(point.x - last.point.x) <= doubleClickSlop
            && abs(point.y - last.point.y) <= doubleClickSlop
    }

    @objc private func handleClick(_ gesture: UITapGestureRecognizer) {
        guard let view else { return }
        let point = gesture.location(in: view)
        let now = ProcessInfo.processInfo.systemUptime
        if Self.isDoubleClick(last: lastClick, time: now, point: point) {
            lastClick = nil
            delegate?.gestureDoubleTapped(at: point)
        } else {
            lastClick = (now, point)
            delegate?.gestureTapped(at: point, shift: gesture.modifierFlags.contains(.shift))
        }
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        guard let view else { return }
        delegate?.gestureDoubleTapped(at: gesture.location(in: view))
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard let view, gesture.state == .began else { return }
        delegate?.gestureLongPressed(at: gesture.location(in: view))
    }

    @objc private func handleHover(_ gesture: UIHoverGestureRecognizer) {
        guard let view else { return }
        switch gesture.state {
        case .began, .changed:
            delegate?.gestureHovered(at: gesture.location(in: view))
        case .ended, .cancelled, .failed:
            delegate?.gestureHovered(at: nil)
        default:
            break
        }
    }
}

extension ViewportGestureController: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        // Two-finger pan and pinch combine into a single pan+zoom feel.
        // (The one-finger orbit recognizer never runs simultaneously: it is
        // single-touch, so the pinch cannot coexist with it.)
        (gestureRecognizer is UIPinchGestureRecognizer && otherGestureRecognizer is UIPanGestureRecognizer)
            || (gestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer is UIPinchGestureRecognizer)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch
    ) -> Bool {
        if gestureRecognizer === orbitRecognizer {
            orbitTouchIsPencil = touch.type == .pencil
            if let view { orbitTouchDown = touch.location(in: view) }
        }
        if gestureRecognizer === tapRecognizer || gestureRecognizer === doubleTapRecognizer {
            tapTouchIsPointer = touch.type == .indirectPointer || Self.everyTouchIsAPointer
        }
        return true
    }

    /// A click is handled either by the click recognizer (at once) or by the
    /// tap pair (after the double-click wait), never both.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === clickRecognizer {
            return delegate?.gestureAllowsImmediateClick() ?? false
        }
        if gestureRecognizer === tapRecognizer || gestureRecognizer === doubleTapRecognizer {
            return !(tapTouchIsPointer && (delegate?.gestureAllowsImmediateClick() ?? false))
        }
        return true
    }
}

extension ViewportGestureController: UIPencilInteractionDelegate {
    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        delegate?.gesturePencilDoubleTapped()
    }
}
