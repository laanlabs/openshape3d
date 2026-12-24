//
//  CatmullRomBezier.swift
//  openshape3d
//
//  The EXACT cubic Bézier spans of the centripetal Catmull–Rom that
//  `SketchEntity.splinePoints` samples — docs/SPLINE_PROFILE_DESIGN.md,
//  slice 0. A sketch spline is drawn as that Catmull–Rom; for the kernel to
//  build the same curve (one B-spline edge per spline, not a polyline), it
//  needs the curve in Bézier form. Each span of a non-uniform Catmull–Rom is
//  a cubic in its parameter, so it is exactly the cubic Bézier that shares
//  its end points and end derivatives:
//
//      C'(t₁) = [ (p₁−p₀)/(t₁−t₀)·(t₂−t₁) + (p₂−p₁)/(t₂−t₁)·(t₁−t₀) ] / (t₂−t₀)
//      C'(t₂) = [ (p₂−p₁)/(t₂−t₁)·(t₃−t₂) + (p₃−p₂)/(t₃−t₂)·(t₂−t₁) ] / (t₃−t₁)
//      B₁ = p₁ + (t₂−t₁)·C'(t₁)/3,   B₂ = p₂ − (t₂−t₁)·C'(t₂)/3
//
//  (uniform knots reduce these to the familiar (p₂−p₀)/2 and (p₃−p₁)/2).
//  An OPEN spline's end spans have no neighbour beyond the end: each is the
//  parabola through the end's three points (`EndParabola`), which meets the
//  next span C1. Degenerate spans — duplicated points — are straight, as
//  `splinePoints` draws them.
//
//  Pure value math; tested against `splinePoints` itself.
//

import Foundation
import simd

nonisolated enum CatmullRomBezier {

    /// One cubic Bézier span: `p0`/`p3` are the interpolated control points
    /// it runs between, `p1`/`p2` the inner Bézier handles.
    struct Span: Equatable {
        var p0: SIMD2<Double>
        var p1: SIMD2<Double>
        var p2: SIMD2<Double>
        var p3: SIMD2<Double>

        /// A straight span — what a degenerate Catmull–Rom span draws.
        static func line(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Span {
            Span(p0: a, p1: a + (b - a) / 3, p2: b - (b - a) / 3, p3: b)
        }

        var isStraight: Bool {
            let d = p3 - p0
            return abs(d.x * (p1 - p0).y - d.y * (p1 - p0).x) < 1e-9
                && abs(d.x * (p2 - p0).y - d.y * (p2 - p0).x) < 1e-9
        }
    }

    /// The spans of the centripetal Catmull–Rom through `points`, in order —
    /// `n` spans when `closed` (the last returns to the first point), `n − 1`
    /// otherwise. Mirrors `SketchEntity.splinePoints` exactly, including an
    /// open spline's parabolic end spans and the straight degenerate spans;
    /// fewer than three points give the straight span(s) it would draw.
    static func spans(_ points: [SIMD2<Double>], closed: Bool) -> [Span] {
        let n = points.count
        guard n >= 2 else { return [] }
        guard n >= 3 else { return [.line(points[0], points[1])] }
        let spanCount = closed ? n : n - 1

        func control(_ i: Int) -> SIMD2<Double> {
            if closed { return points[((i % n) + n) % n] }
            return points[min(max(i, 0), n - 1)]
        }

        var out: [Span] = []
        out.reserveCapacity(spanCount)
        for span in 0..<spanCount {
            if !closed, span == 0 || span == n - 2 {
                // An open spline's end span has no neighbour beyond the end.
                out.append(endSpan(points, last: span != 0)
                    ?? .line(points[span], points[span + 1]))
                continue
            }
            let p0 = control(span - 1), p1 = control(span)
            let p2 = control(span + 1), p3 = control(span + 2)
            // Centripetal parameterisation (alpha = 0.5), as splinePoints.
            let t0 = 0.0
            let t1 = t0 + simd_length(p1 - p0).squareRoot()
            let t2 = t1 + simd_length(p2 - p1).squareRoot()
            let t3 = t2 + simd_length(p3 - p2).squareRoot()
            guard t1 > t0, t2 > t1, t3 > t2 else {
                out.append(.line(p1, p2))
                continue
            }
            let d1 = ((p1 - p0) / (t1 - t0) * (t2 - t1) + (p2 - p1) / (t2 - t1) * (t1 - t0)) / (t2 - t0)
            let d2 = ((p2 - p1) / (t2 - t1) * (t3 - t2) + (p3 - p2) / (t3 - t2) * (t2 - t1)) / (t3 - t1)
            let h = t2 - t1
            out.append(Span(p0: p1, p1: p1 + d1 * (h / 3), p2: p2 - d2 * (h / 3), p3: p2))
        }
        return out
    }

    /// The parabola through an open spline's first (or last) three points,
    /// at the centripetal parameters 0, `a`, `a + b`: the curve of the end
    /// span. The Catmull–Rom tangent at the middle point IS this parabola's
    /// derivative there, so the end span joins the next one with an equal
    /// derivative (C1) and the spline leaves its end point already curving
    /// (issue #192: with the missing neighbour clamped to the end point the
    /// end spans came out straight, a corner at the second point). Nil when
    /// two of the three points coincide.
    struct EndParabola {
        var q0: SIMD2<Double>, q1: SIMD2<Double>, q2: SIMD2<Double>
        var a: Double, b: Double

        init?(_ q0: SIMD2<Double>, _ q1: SIMD2<Double>, _ q2: SIMD2<Double>) {
            let a = simd_length(q1 - q0).squareRoot(), b = simd_length(q2 - q1).squareRoot()
            guard a > 0, b > 0 else { return nil }
            self.q0 = q0; self.q1 = q1; self.q2 = q2; self.a = a; self.b = b
        }

        func point(_ t: Double) -> SIMD2<Double> {
            let c = a + b
            return q0 * ((t - a) * (t - c) / (a * c))
                - q1 * (t * (t - c) / (a * b))
                + q2 * (t * (t - a) / (c * b))
        }

        func derivative(_ t: Double) -> SIMD2<Double> {
            let c = a + b
            return q0 * ((2 * t - a - c) / (a * c))
                - q1 * ((2 * t - c) / (a * b))
                + q2 * ((2 * t - a) / (c * b))
        }
    }

    /// The first three points' parabola (`last: false`) or the last three's.
    static func endParabola(_ points: [SIMD2<Double>], last: Bool) -> EndParabola? {
        let n = points.count
        guard n >= 3 else { return nil }
        return last ? EndParabola(points[n - 3], points[n - 2], points[n - 1])
                    : EndParabola(points[0], points[1], points[2])
    }

    /// An open spline's first or last span as the cubic Bézier that is
    /// exactly its end parabola. Nil for coincident points (a straight span).
    private static func endSpan(_ points: [SIMD2<Double>], last: Bool) -> Span? {
        guard let q = endParabola(points, last: last) else { return nil }
        let (from, to, h) = last ? (q.a, q.a + q.b, q.b) : (0, q.a, q.a)
        let start = last ? q.q1 : q.q0, end = last ? q.q2 : q.q1
        return Span(p0: start, p1: start + q.derivative(from) * (h / 3),
                    p2: end - q.derivative(to) * (h / 3), p3: end)
    }

    /// The point on a span at `u` ∈ [0, 1].
    static func point(_ s: Span, _ u: Double) -> SIMD2<Double> {
        let v = 1 - u
        return s.p0 * (v * v * v) + s.p1 * (3 * v * v * u) + s.p2 * (3 * v * u * u) + s.p3 * (u * u * u)
    }

    /// The derivative dB/du on a span.
    static func derivative(_ s: Span, _ u: Double) -> SIMD2<Double> {
        let v = 1 - u
        return (s.p1 - s.p0) * (3 * v * v) + (s.p2 - s.p1) * (6 * v * u) + (s.p3 - s.p2) * (3 * u * u)
    }

    /// Signed area enclosed by closed spans (CCW positive), by Green's
    /// theorem: ½ ∮ (x dy − y dx). On each span the integrand cross(B, B′) is
    /// a polynomial of degree 5, which 3-point Gauss–Legendre integrates
    /// EXACTLY — so this is closed-form, not an approximation.
    static func signedArea(_ spans: [Span]) -> Double {
        // Gauss–Legendre nodes/weights on [0, 1].
        let s = (3.0 / 5.0).squareRoot()
        let nodes = [0.5 - s / 2, 0.5, 0.5 + s / 2]
        let weights = [5.0 / 18, 8.0 / 18, 5.0 / 18]
        var total = 0.0
        for span in spans {
            for (u, w) in zip(nodes, weights) {
                let b = point(span, u), d = derivative(span, u)
                total += w * (b.x * d.y - b.y * d.x)
            }
        }
        return total / 2
    }
}
