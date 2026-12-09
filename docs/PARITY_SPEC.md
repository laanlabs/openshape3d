# Parity Specification

**openshape3d** — feature-for-feature product spec derived from the reference app's published help
Center (manual + tutorial corpus, extracted 2026-07-18), with an honest status
audit against the current source tree.

> **Status audit refreshed 2026-07-22.** The original audit was written at v0.5
> (post-Phase C tranche 1) and went stale once Phase D/E/F landed: §4.3
> Chamfer/Fillet, §4.4 Shell, §6.6 Variables, §10.1 History sidebar and §3.1
> Constraint Settings were all still marked ❌ despite shipping (each now has
> unit + UI test coverage). Those five are corrected below. When you add a
> feature, update its Status line here in the same change — a stale audit is
> worse than no audit, because it causes work to be redone.
>
> Ordered roadmap with acceptance criteria: `MODELING_PARITY_GOALS.md`.
> Kernel split (OCCT vs Euclid): `OCCT_BREP_PORT_DESIGN.md`.

## Legend

**Status**

- ✅ **implemented** — behavior exists and matches the spec in substance.
- 🟡 **partial** — a real subset exists; the "missing" note lists the gap.
- ❌ **not implemented** — nothing of the behavior exists in the app.

**Feasibility** (what the feature needs beyond what we have)

- `[mesh-kernel OK]` — achievable with the current Euclid mesh-CSG kernel plus
  app/renderer/UI code. No commercial component required.
- `[needs constraint solver]` — requires a 2D geometric constraint solver
  (the reference app uses Siemens D-Cubed; open fallback: planegcs / SolveSpace solver).
- `[needs history engine]` — requires a parametric feature graph with
  re-evaluation (feature tree, dependency tracking, rebuild).
- `[needs B-rep kernel]` — requires exact boundary representation
  (the reference app uses Siemens Parasolid; open fallback: OpenCASCADE).
- `[platform/service]` — cloud, account, collaboration, or OS-integration
  work; no geometry involved.

Status verified against: `openshape3d/Kernel/` (`KernelOps`, `ProfileDetector`,
`FaceTopology`, `SketchTypes`, `SketchPlanes`, `MeasureKit`, `SweepLoftKit`,
`SplitKit`, `PatternKit`, `TextSketch`, `ProjectionKit`, `SketchTransform`,
`SketchOffset`, `ExpressionEvaluator`, `STLExporter`,
`STLImporter`, `OBJExporter`, `ThreeMFExporter`, `EuclidBridge`),
`Kernel/ConstraintSolver/` (`Solver`, `Constraints`, `SketchConstraintTypes`,
`SketchSolverBridge`, `LinearAlgebra`), `Editor/`
(`EditorViewModel`, `EditorMode`, `SnapEngine`, `SketchTessellator`), `Model/`
(`Commands`, `DocumentSession`, `UndoStack`, `PersistenceModels`),
`Interaction/` (`HitTester`, `MoveGizmoController`, `ViewportGestureController`,
`PlanePicking`, `SketchHitTester`, `SketchTrimmer`), `Rendering/` (`Renderer`,
`Camera`, `CameraAnimator`, `GizmoRenderer`, `OrientationCube`), `UI/`
(`EditorView`, `ToolPaletteView`, `NumericInputBar`, `ItemsPanelView`,
`SelectionInfoBar`, `SketchConstraintOverlay`, `SketchDimensionOverlay`,
`ProjectGalleryView`).

---

# 1. Sketch menu

The reference app's top-level structure: sketches are 2D, drawn on a sketch plane or planar
body face; they define profiles for Extrude, Revolve, Loft, Sweep. Closed
sketches are extrudable/revolvable regions; open sketches serve sweeps, guide
rails, and projected curves. Item colors: GREEN = fully defined, BLUE =
under-defined.

**Sketch-entry conventions:** opening or creating a sketch auto-activates the
**Line** tool with a tip banner (documented repeatedly across the corpus).
Sketch tools are STICKY — they stay active after each placement; drop the
active tool via Escape or right-click, re-enter it via its hotkey.

### 1.1 Line

**Spec:** Desktop: click to add an endpoint, drag, click the next endpoint;
click-chains build a connected polyline by default. Escape cancels/exits the
active endpoint; Backspace removes the last-placed point (finishing the
chain once none remain); Enter sets the final endpoint and finishes. Auto-finish when
the last endpoint closes onto the initial endpoint. Right-click stops the
current chain; a second right-click drops the tool. Typing a number + Enter
mid-draw assigns a locked length dimension to the segment. Touch/pen: draw like
on paper, lift the pen to finish; start from a previous endpoint to chain.
Snapping to an axis while placing creates a Coincident constraint to that
axis — this drawing-time auto-constraint is the ONLY way to tie geometry to
the axes, because the origin/axes cannot be referenced by dimensions or
constraints afterwards (see §2.2's origin/axis restriction).
History params per sketch step: Plane (Edit…/Select…), Projection.
**Status:** 🟡 partial — **live dimensions while drawing** (`LiveDimensionKit`
+ `SketchLiveDimensionOverlay`): a stroke in flight reads its own size — width
and height as a rectangle is dragged out, Ø across a circle (swinging to
follow the drag, ticked where it meets the curve), length for a line, R for an
arc. Leader offsets are a fraction of the measured span, so a 5 mm shape and a
5 m shape annotate identically, and the readout honours the Units setting.
Nothing is stored and the overlay is non-interactive, so it can never steal a
tap from a real dimension label. Also drag-defined segments with chain
continuation: after
a stroke, the next stroke starting on the previous endpoint pre-anchors there
(`chainAnchor`), and a stroke that closes onto the chain's first point
finishes the chain (`EditorViewModel.beginSketchStroke/endSketchStroke`,
`SketchEntity.line`), with typed snapping (`SnapEngine.SnapKind`): endpoint,
midpoint, centre (rectangles now expose edge midpoints and a centre snap) and
grid, ranked so the expected snap wins when several are in range. The snap
under the pointer is NAMED on screen while drawing — "Endpoint" / "Midpoint" /
"Center" (`SnapChipOverlay`), the way the reference app makes an otherwise invisible
snap legible before the stroke commits; the grid stays unnamed since it is
always on.
Missing: tap-tap polyline chaining, Escape/Enter semantics, numeric length
entry mid-draw, auto-constraints, dimension labels.
**Feasibility:** core [mesh-kernel OK]; locked dimensions [needs constraint solver]

### 1.2 Line/Arc — Automatic mode (pen)

**Spec:** Pen-only. Starting to draw on a defined sketch plane auto-enters
sketch mode and auto-detects whether a stroke is a line or an arc; WIGGLE the
pen mid-stroke to switch between arc and line. Override via the "Line Type"
menu below Line/Arc: Automatic (default) | Line | Arc.
**Status:** 🟡 partial — `StrokeClassifier` implements the detection and the
`LineType` (Automatic | Line | Arc) override. Automatic reads a stroke as an
arc only when it bows past 2% of its chord AND a Kåsa circle fit explains the
samples clearly better than the straight chord does, so ordinary hand tremor
and a 3°-of-a-huge-circle stroke both stay lines. Fitted arcs recover the
drawn radius and centre and are stored CCW, so a clockwise stroke becomes the
same arc walked the other way rather than a 270° one. **Wiggling mid-stroke
toggles the result** (spec §1.2): the scribble is detected from repeated
sharp direction reversals over segments short relative to the stroke, its own
samples are excluded from the fit so the geometry is not dragged with it, and
a straight stroke toggled to an arc gets a visible tenth-of-chord default bow
(there is no fitted curvature to use) that the §1.3 bulge drag can then
adjust. Both thresholds are relative to the chord, so classification does not
change with zoom. The Pencil-exclusion fix stands
(`ViewportGestureController.attach` accepts `.pencil`). Covered by
`StrokeClassifierTests`. **Missing:** the Line Type menu UI and wiring the
classifier into the live stroke preview.
**Feasibility:** [mesh-kernel OK] — confirmed, this is all app code.

### 1.3 Arc

**Spec:** Desktop: click-drag two endpoints, drag to adjust bulge, click to
finalize; Escape finishes; "Exit Sketching" leaves sketch mode. Touch: Line/Arc
with Line Type = Arc, draw with pen, complete by tapping outside the sketch.
Hotkey A. Arc angle can be dimensioned (e.g. 90° = quarter arc); radius
dimensionable.
**Status:** 🟡 partial — touch-first arc: drag places the chord endpoints,
then a drag on the pending arc adjusts the bulge; committed on the next tool
action / tap elsewhere (`SketchEntity.arc`, `EditorViewModel.PendingArc`).
Arcs tessellate into profiles whose endpoints chain with lines
(`SketchTessellator`, `ProfileDetector`); arc endpoints/centers are snap
points. Missing: desktop click-click-drag-click flow, angle/radius
dimensions, hotkey.
**Feasibility:** [mesh-kernel OK]

### 1.4 Spline (Fit / Control)

**Spec:** Two types, chosen under Sketch > Spline. **Fit Point**: curve passes
through each marked point; draw segment then click to add pass-through points;
Escape/Backspace finishes; move points by dragging after exiting; per-point
tangent handles adjust curvature; add point via right-click > "New Spline
Point" (desktop) or long-tap on curve (touch); remove via select + Delete.
**Control Point**: points are vertices of a guiding control polygon; drag the
control points, not the curve. Break/Join badge on a selected spline point
breaks or joins splines there. Spline points can be toggled sharp/smooth;
collinear control points produce tangency (1 collinear point = G1, 2 = G2).
Hotkey I. Splines never have midpoints or center points. Segment-insertion
workflow: make an existing spline point sharp, Disconnect it, drag open a
gap, draw the new segment into the gap, then re-smooth the junction points.
**Status:** 🟡 partial — the **fit spline** ships as a first-class
`SketchEntity.spline(points:closed:)`, integrated across the whole sketch
pipeline: centripetal Catmull–Rom tessellation (interpolates every control
point; will not cusp on unevenly-spaced input), rendering, hit-testing,
snapping to fit points, translate/rotate/scale, mirror, pattern, symbols,
length measurement, DXF export (as a POLYLINE — the R12 subset has no SPLINE
entity), profile chaining through an open spline's ends, and **use as a sweep
spine** (§4.11). Open splines expose their endpoints to the solver and
auto-constrainer so they weld to neighbouring geometry. Covered by
`SplineTests`.
**Drawing tool (2026-10-12):** Sketch ▸ Spline in the palette (and Command
Search). A Fit Point / Control Point switch sits over the sketch; taps place
points with a live preview (Control Point also draws its control polygon);
Finish, Return or a double-tap ends it open, tapping the first point again
closes it into a profile, Escape drops it, Delete takes back the last point.
Control Point is a cubic B-spline (clamped open, periodic closed) and is
stored as the fit points that reproduce it within 0.1 mm
(`SplineConstruction`, `SplineConstructionTests`, `SplineUITests`).
**Missing:** editing a committed spline by its control polygon (it is edited
through its fit points), per-point tangent handles, sharp/smooth points and
Break/Join, interior points as solver variables, tangent constraints at the
ends, spline trim/offset, and curved END spans — an open fit spline's first
and last spans are straight because `splinePoints`, `CatmullRomBezier` and the
OCCT bridge all clamp the end neighbours (changing it needs the C++ bridge
too).
**Feasibility:** drawing/editing [mesh-kernel OK]; tangent constraints
[needs constraint solver]

### 1.5 Rectangle (Center / Diagonal / Three-point)

**Spec:** Type menu below "Rectangle". **Center**: first point is center AND
anchor (anchor marked with an X); drag outward. **Diagonal**: two opposite
corners, drag the diagonal from the anchor. **Three-point**: baseline first
(click, move, click), then height perpendicular to it; remaining sides
auto-created. Hotkey R. Numeric entry before placing fixes dimensions.
**Status:** ✅ implemented — Diagonal, Center and Three-Point, switched from
the type menu over the sketch (`RectangleType`, `RectangleConstruction`);
rotated rectangles are four constrained lines so dimensions, trim, projection
and profiles work on them.

### 1.6 Circle

**Spec:** Click center, click diameter (desktop) or drag from center (touch).
Typing a value before placing the second point sets the dimension exactly.
Label shows RADIUS or DIAMETER per the "Circular Annotations" setting. Hotkey C.
**Status:** 🟡 partial — center + drag-radius implemented
(`SketchEntity.circle`); center is a snap point. Missing: numeric entry while
drawing, dimension label on selection, Circular Annotations setting.
**Feasibility:** [mesh-kernel OK]

### 1.7 Ellipse

**Spec:** Click to place center/point, draw first axis, click to fix its
diameter, move perpendicular for the second axis, click to finish. Numeric
major/minor entry supported. Major and minor radii dimensionable.
**Status:** 🟡 partial — drag-drawn ellipse entity (center + two radii +
rotation, `SketchEntity.ellipse`), tessellated into closed profiles;
center is a snap point. Missing: two-axis click flow, numeric major/minor
entry, dimensions.
**Feasibility:** [mesh-kernel OK]

### 1.8 Polygon

**Spec:** Closed profile with N EQUAL sides; type menu offers Triangle,
Pentagon, Hexagon, Octagon. Click center, move to define radius, click outer
vertex. Numeric radius before placing. After placement two labels appear:
sides-count and radius — the sides label is only available immediately after
creation (disappears once anything else is selected). Hotkey G.
**Status:** 🟡 partial — center + drag-radius regular N-gon
(`SketchEntity.polygon`); the side count is set in the numeric bar
(`polygonSides`, default 6); vertices are snap points; closed profiles
detected. Missing: type menu (Triangle/Pentagon/Hexagon/Octagon), numeric
radius before placing, post-creation sides/radius labels.
**Feasibility:** [mesh-kernel OK]

### 1.9 Offset Edge (sketch mode)

**Spec:** Creates sketch elements offset from existing elements by a distance.
Type menu: Single (one edge) | Chain (connected chain/loop). Select element,
use gizmo to set offset direction + distance. If the selected item is shared by
multiple loops, an arrow shows per loop — pick the arrow of the loop to offset.
Finish with "Exit Sketching". Hotkey O. Used constantly in tutorials for wall
thickness (e.g. offset outer edge 1 mm and cut).
**Status:** 🟡 partial — **the tool ships (2026-08-27).** "Offset" in the
sketch palette (hotkey **O**, routed through `CommandRegistry`) arms a pick
mode: taps toggle sketch entities, the bar carries the Single/Chain type and
a signed distance, the result previews live in the pending colour while the
picked sources highlight, and Apply commits the offset copies as new sketch
entities in one undoable step. Committing keeps the tool armed for the next
offset, matching the reference app. `SketchOffset.entitiesToOffset` does the Single vs
Chain expansion (Chain walks `ProfileDetector.connectedEntityIDs`, and
returns in SKETCH order because the mitring walk depends on it); the offset
itself is the existing unit-tested `SketchOffset`. Covered by
`SketchOffsetSelectionTests` + `SketchOffsetUITests`.
**Missing:** the drag gizmo (distance is typed, as with Shell), and
loop-arrow disambiguation when the picked item is shared by multiple loops —
today the sign of the distance chooses the side.
**Feasibility:** [mesh-kernel OK] (polyline/arc offsetting is 2D geometry)

### 1.10 Move/Rotate (sketch mode)

**Spec:** Moves/rotates sketch elements with the gizmo (arrows + center tiles,
dimension labels for precise movement). Double-click/double-tap selects a whole
connected group. Copy badge (turns BLUE when active) moves/rotates a duplicate.
Complete by selecting empty grid area. Direct manipulation without the tool:
elements/edges/points can simply be dragged. With the default view, dragging
the gizmo center tiles moves a sketch along/between planes.
**Status:** 🟡 partial — direct manipulation (drag edits an entity, control
points win, one coalesced `UpdateSketchEntityCommand` per drag) PLUS the
selection gizmo: a move handle + rotate ring at the selection centroid
(`sketchGizmoSegments`, `beginSketchGizmoDrag`, `SketchTransform`), a Copy
chip that turns blue and drags duplicates (`sketchCopyOnDrag`), and
double-tap selecting the connected chain via endpoint adjacency
(`ProfileDetector.connectedEntityIDs`). Missing: dimension labels on the
gizmo, between-plane moves via center tiles.
**Feasibility:** [mesh-kernel OK]; copy-that-loses-constraints details
[needs constraint solver]

### 1.11 Pattern (sketch — Linear / Circular)

**Spec:** Evenly-spaced copies of selected sketch elements. **Linear**: drag a
gizmo arrow for direction 1 (live preview of last + intermediate copies);
badges: Pattern Definition = Total distance (center-to-center first→last) |
Spacing distance (adjacent centers), Quantity; second arrow makes a 2-axis
grid, each direction with signed distance and its own quantity. **Circular**:
draggable center point (snaps to geometry centers, repositionable anytime);
drag rotation arrow — a thick half-arc + signed numeric readout visualizes the
total angle, snapping to 360° near full turn; badges: Total angle | Spacing
angle, Quantity, Orientation = Uniform (copies keep orientation) | Rotated
(rotate about center; type NOT changeable after creation). A pattern icon at
the center point (or hover any instance) re-opens editing. Instances cannot be
individually deleted while the pattern constraint exists; selecting the pattern
icon and pressing Delete "applies" the pattern, making instances unique.
Dimension fields and Quantity accept variables and expressions. Auto-creates a
sketch pattern constraint linking all instances. Interaction edge cases:
dragging ANY instance point moves the whole pattern; snapping the first
instance's center to the origin or construction geometry adds a Coincident
constraint and — once a dimension is added — turns the pattern GREEN with
pattern-rotation as the sole remaining DOF (lockable via an angled
construction line). Documented failure mode: constraining the LAST copy
breaks the pattern when Quantity shrinks below it — constrain the first copy
instead.
**Status:** 🟡 partial — static copies: with a profile armed for extrude,
the palette Pattern patterns the profile's entities in-plane — Linear
(X/Y direction + spacing) or Circular about the sketch origin (total
angle, rotated instances) — with accent-blue ghost previews and one
CompositeCommand of `AddSketchEntityCommand`s (`PatternKit`,
`commitSketchPattern`). Missing: gizmo-driven direction/center dragging,
Total-distance definition, 2-axis grids, the live pattern constraint,
re-editing, variables.
**Feasibility:** static copies [mesh-kernel OK]; live pattern constraint &
re-editing [needs constraint solver] + [needs history engine]

### 1.12 Text

**Spec:** Adds text as sketch PROFILES on a default plane, planar face, or
construction plane. Entry: Sketch > Text (view normal to plane), or pre-select
face/plane then "Add Text" in the adaptive menu. Dialog: Content, Font
(all fonts installed on the device), Height, Alignment → Continue → position
with gizmo → Done. After Continue the POSITION stays fully editable — drag,
X/Y pad values, rotation, and a relocatable reference point for precise
placement — while the string and size are immutable. After completion text is
editable only as sketch elements.
Fonts with discontinuous sections may need cleanup before solid use.
**Status:** 🟡 partial — Text in the sketch palette: tap a baseline point on
the active sketch plane → dialog (Content, Height, curated Font list) →
glyph outlines land as polygon/line sketch entities in one undo step
(`TextSketch` via Core Text, `commitText`); the resulting closed loops fill
and extrude like any profile. Missing: alignment option, the full
installed-font list, post-Continue gizmo repositioning (position is fixed
at the tapped point), pre-selected face entry.
**Feasibility:** [mesh-kernel OK] (Core Text glyph outlines → sketch profiles)

### 1.13 Project — Sketches (sketch mode; also Tools > Project)

**Spec:** Projects sketches, edges, faces, or entire bodies onto another face
or sketch plane. Projection Type: Edges (new body edges) | Sketches (new sketch
items). Selection flow: pick items to project (blue badges; tap badge to
change/cancel) → pick target surface (PURPLE, live preview) → Done. Sketch
projections have a "Linked sketch" option: linked previews in MAGENTA and
auto-updates with the source; unlinked is a static editable copy. Planar
targets accept edge and sketch projections; non-planar targets accept edge
projections only. Edge projections split the target surface into regions and
follow the source parametrically. A sketch positioned mid-body projects both
ways (forward + backward vectors) and slices through both sides. Merge
mechanics: re-running Project with a new selection and the SAME target
appends the items into the existing projection sketch; if no target is
assigned yet, the next clicked candidate face/plane is auto-assigned as the
target; individual projected edges can be deleted from the resulting sketch.
Drag-and-drop shortcut: select a sketch region and drag-drop it onto a
displayed construction plane to project that region's outline onto the plane.
Projected sketch entities render PURPLE/VIOLET and are LOCKED in place
(cannot be dragged); projections from a hidden source sketch stay live.
Hotkey P.
**Status:** 🟡 partial — the unlinked CNC-flat-layout core: Project in the
sketch palette, then tap a visible body — its feature edges flatten onto
the active sketch plane as regular, editable line entities in one undo
step (`ProjectionKit.project`, `projectTappedBody`); re-running on the
same sketch appends, and projected entities delete like any others.
Missing: sketch/edge-selection sources, silhouette outlines, linked
(magenta, auto-updating) projections, purple/locked rendering, non-planar
targets, drag-and-drop shortcut.
**Feasibility:** unlinked planar sketch projection [mesh-kernel OK]; linked
projections [needs history engine]; edge projections that split faces
[needs B-rep kernel]

### 1.14 Trim

**Spec:** Removes sketch segments between two intersections or within a
boundary. In a sketch: Sketch > Trim, tap/click each unwanted segment — it is
removed immediately. Complete by tapping empty grid area or Escape. Hotkey T.
Supports the "overbuild then trim" workflow (draw lines past intersections,
trim the excess).
**Status:** ✅ implemented — Trim tool in the sketch palette: tapping an
entity removes the span between its nearest intersections with the other
entities (lines split exactly, arcs/circles by angle, circles trim to arcs,
rects explode into lines, uncrossed entities are removed whole); one
undoable `TrimCommand` per tap (`SketchTrimmer`, `performTrim`). The
"overbuild then trim" workflow works. Keyboard (hotkey T / Escape) rides the
app-wide §8.4 gap.
**Feasibility:** [mesh-kernel OK]

### 1.15 Delete (sketch)

**Spec:** Select sketch element(s) within a sketch, then Delete. Finish with
Escape or "Exit sketching".
**Status:** ✅ implemented — tap toggles entity selection while sketching;
the palette Delete removes the selection as one undoable
`RemoveSketchEntitiesCommand`; "Exit Sketching" finishes. (Escape rides the
§8.4 keyboard gap.)
**Feasibility:** [mesh-kernel OK]

### 1.16 Symbol

**Spec:** A special sketch object: a collection of sketch elements holding
their relative shape, placed and reused as a unit.
**Status:** 🟡 partial — palette "Symbol" captures the selected sketch
entities as a named symbol (name prompt; entities are normalized about the
group centroid, `SymbolKit.capture`), and "Insert" lists the document's
symbols — choosing one arms tap-to-place, each tap stamping one transformed
instance into the sketch as a single undoable command
(`SymbolKit.instantiate` → `AddSketchEntitiesCommand`). Symbols persist and
list/rename/delete in the
Items Manager. Missing: rotate/scale during placement, editing a symbol
definition after capture, rigid instances under constraint edits (no
solver).
**Feasibility:** [mesh-kernel OK] (grouping/instancing is app code); keeping
instances rigid under constraint edits [needs constraint solver]

### 1.17 Helix

**Spec:** Listed among the sketch primitives (Line, Arc, Circle, Ellipse,
Polygon, Rectangle, Spline, Helix): a helical 3D curve, usable e.g. as a
Sweep path. (Helical SOLIDS come from Revolve's Elevation param, §4.10.)
**Status:** 🟡 partial — not a sketch entity, but the primary use case
works: "Helix" in the extrude bar sweeps the armed profile along a
exact helix that starts at the profile (axis/radius/pitch/turns dialog:
about a cylinder's axis lying in the sketch, about a vertical or
horizontal line in the sketch, or about the sketch normal; `HelixKit.spec`,
`commitHelixSweep`). Missing: a persistent helix curve entity reusable as
a generic sweep path.
**Feasibility:** [mesh-kernel OK] (tessellated helix polyline)

---

# 2. Sketch controls

### 2.1 Sketch states & degrees of freedom

**Spec:** Each sketch item has exactly three DOF: rotation, horizontal,
vertical movement. Fully-defined = GREEN (zero DOF; changes only when a
constraint/dimension is edited); under-defined = BLUE (≥1 DOF). Point states:
fully-defined point GREEN (anchor), under-defined BLUE. Connected points take
the color of the connected item with the GREATER freedom. Connected-point
kinds: Coincident (point rides a line/curve or its extension), Midpoint (stays
at line center as length changes), point-to-point (move together). Dragging
geometry is the DOF test: a fully constrained sketch does not move when
dragged. Points that are connected render with a FILLED CENTER; locked points
render SOLID BLUE.
**Status:** 🟡 partial (Phase C tranche 1) — the solver derives the sketch's
degrees of freedom from the null space of the numeric constraint Jacobian
(`SketchSolverBridge.entityStates` / the `dof` returned by `solve`), and the
sketch pill shows a state chip: **green "Fully defined"** at 0 DOF, **blue
"Under-defined — N DOF"** otherwise (`SketchStateChip`). Dragging IS the DOF
test — a fully-constrained sketch springs back (drag routed through the solver,
`updateSolvedSketchEntityDrag`), and under-defined geometry follows the drag
live. Missing: the per-POINT color states (filled-center connected points,
solid-blue locked points) — state is currently surfaced at the sketch level,
not per point.
**Feasibility:** [needs constraint solver] — solver shipped.

### 2.2 Editing sketch dimensions

**Spec:** Every sketch element has a dimension label. Click item → click label
→ type (or click again for numpad). Simple math accepted in the field
(12+34, 50/2). Touch: tap label → numpad/calculator → check mark. Types:
length, diameter, radius, angle. Length Distance Type badge next to the label:
Absolute | Horizontal | Vertical projection. Diameter needs Circular
Annotation = "Radius and Diameter"; radius applies to circles/arcs/ellipses
(major/minor). PAIRWISE dimensions: select TWO sketch elements/points/edges
and add a linear distance dimension between them (canonical uses:
line-to-centerline distance, edge-to-edge and point-to-point gaps). Angle
between any two lines/arcs/splines (connected or not): select both, enter
value. Label mechanics: the dimension TEXT position is draggable and Enter
pins it; double-clicking a line reopens its dimension input; trimming a full
circle to an arc auto-converts its diameter dimension to a radius dimension.
Secondary point rule: when dimensioning between two points, the
SECOND-selected point is the one that moves (this rule operates beyond the
Anchored Sketch Entity setting). Origin/axis restriction: dimensions and
constraints CANNOT reference the sketch origin or the grid axes as operands —
the documented workaround is a LOCKED construction-line crosshair drawn over
the origin, which then serves as the reference (Layout sketch technique).
Fully-defined dimensions stay visible/editable
outside sketch mode when visibility is on. The solver refuses a dimension on an
already fully-solved region.
**Status:** 🟡 partial (Phase C tranche 1) — **driving dimensions** exist for
length, radius, diameter, and angle. Selecting geometry surfaces an editable
candidate label in the sketch overlay (`SketchDimensionOverlay`); tapping opens
an inline numeric field that accepts **inline arithmetic** (`25.4/2`, via
`ExpressionEvaluator`) and, on commit, sets the driving value and re-solves so
the geometry is driven to it (verified end-to-end by `DimensionUITests`).
Pairwise point-to-point and point-to-line distances are supported, as is angle
between two lines. Dimensions list under **Constraints** in the Items panel and
Delete removes them (undoable). The **solver refuses** a value that
over-constrains / conflicts with the existing dimensions (residual-norm check,
non-blocking message — not applied). Missing: the Distance-Type badge
(absolute/horizontal/vertical projection), diameter Circular-Annotation
setting, draggable dimension-TEXT position, double-click-to-reopen, the
diameter→radius auto-convert on trim, the secondary-point move rule, the
origin/axis operand restriction + locked-crosshair workaround, and visibility
outside sketch mode. (Tool-parameter numeric editing — extrude distance,
revolve angle, offset-plane distance, axis moves, scale factor, polygon sides,
legacy primitive W/D/H — remains as before; see §18.)
**Feasibility:** [needs constraint solver] — solver shipped (label UI is app code)

### 2.3 Using sketch planes

**Spec:** A sketch plane must be defined before sketching. Ways in: select
Sketch → THREE plane rectangles appear at the origin (XY/XZ/YZ; grid
auto-follows the hovered plane; clicking rotates the camera orthographic
head-on); tap/double-tap a planar face or construction plane; hover + Space
bar with a tool active; via Orientation Cube or Views. Snap references when a
body intersects the sketch plane: face center, edge midpoint, edge endpoint,
and MAGENTA cross-sketch intersection points. Starting a line from a
body/plane intersection point automatically creates a coincidence to those
elements, so the sketch FOLLOWS body changes — e.g. editing a Shell thickness
moves the sketch with it ("Sketch with design history"). "Normal to Sketch" button
restores the head-on view after orbiting mid-sketch. Each sketch is an item in
the Items Manager and a step in History; continuing on the same plane
immediately after edits the same sketch item, otherwise a new item is created.
**Status:** 🟡 partial — the plane-definition mechanisms exist: selecting a
sketch tool with no plane shows the THREE world-plane tiles at the origin
("Choose a sketch plane", `PlanePicking.worldTiles` rendered by
`GizmoRenderer`); tapping a tile, a planar body face, a construction plane,
or the bare ground starts the sketch there with a head-on camera animation
(`handlePlanePick`, `moveCameraHeadOn` for arbitrary planes); a selected
face also offers "Sketch" directly (`startSketch` reads the face plane).
Same-plane sketches are reused as one sketch item (the reference app's rule), and
re-opening an auto-hidden sketch makes it visible again (`beginSketch`).
Missing: hover grid-follow, Space-bar entry, body-intersection snap points
and the associative intersection coincidence, Normal to Sketch button.
**Feasibility:** [mesh-kernel OK]

### 2.4 Changing a sketch plane / moving sketches

**Spec:** In sketch mode, Move/Rotate lets you drag the gizmo center tiles to
translate a sketch along/between planes (set default view first via
double-tapping the Orientation Cube). Selecting a sketch outside sketch mode
shows the transform gizmo auto-aligned to the sketch's orientation; the Copy
toggle produces sketch copies.
**Status:** 🟡 partial — a sketch can be RE-HOSTED on another plane:
`ChangeSketchPlaneCommand` + `EditorViewModel.changeSketchPlane(of:to:)`
(one undo step) with `availableSketchPlanes(for:)` listing the ground plane
plus every construction plane, excluding the current one. Entity coordinates
are plane-local so the drawing keeps its shape and simply lands on the new
plane, and dependent features rebuild — an extrude follows the sketch.
Covered by `ChangeSketchPlaneTests`.
**Missing:** the UI entry point for it, sketches being selectable as objects
outside sketch mode, the auto-aligned transform gizmo, dragging a sketch
between planes, and the Copy toggle.
**Feasibility:** [mesh-kernel OK]

### 2.5 Sketch pattern constraint

**Spec:** Auto-created by the Pattern tool (never manually). Edits to one
instance propagate to all. Re-select any member sketch to re-activate the
pattern badges and adjust definition/distance/quantity. Delete via the badge +
"Delete Constraints": permanently breaks the link, instances become individual.
**Status:** 🟡 partial — the pattern LINK ships (`SketchPatternLink` on the
sketch + `SketchPatternKit`): instances stay slaved to their seed, so editing
the seed (position, radius, …) regenerates every copy, and instance IDs are
preserved so selections/references survive. Any member resolves back to its
link (`link(owning:)`), which is what re-activates the pattern on re-select.
`unlink` implements "Delete Constraints" — the copies remain as individual
entities and simply stop following. Links persist, and pre-§2.5 documents
still load. Covered by `SketchPatternLinkTests`.
**Missing:** the badge UI for adjusting definition/distance/quantity, and
wiring the Pattern tool to create the link automatically (it still emits
unlinked copies).
**Feasibility:** [mesh-kernel OK] — regeneration is deterministic, so this did
NOT need the solver.

### 2.6 Snapping options & guides

**Spec:** Snaps/Guides popover toggles: Grid; Sketch Guidelines (VIOLET
extension lines — horizontal, vertical, along a previous line, perpendicular
to it, and also Equal, Symmetric, Tangent, and Parallel relations; guideline
intersections snappable; drawing along a guide auto-adds the
matching constraint); Sketch Guidepoints (endpoints, midpoints, arc centers,
profile centers); 3D Guidepoints (body vertices, edges, edge midpoints, face
centers, hole centers); Distant Edges (out-of-plane reference geometry
projected into the sketch plane in orthogonal views). Guideline memory:
dragging a point over an element "memorizes" it and projects its guide;
releasing on the guide creates a Coincident constraint to the element's
(possibly extended) path — hovering later shows a DASHED VIOLET guide. Hovering
an arc yields a curved guideline (its full circle). Show settings: guide-point
visibility and Snapping Hints (text next to pointer, e.g. "endpoint",
"midpoint", "sketch center"). Snap points are suggestions only.
**Status:** 🟡 partial — `SnapEngine` snaps to sketch endpoints, line
midpoints, rect corners, circle/ellipse/arc centers, arc endpoints, and
polygon vertices; to the corners, edge midpoints, centers and edges of the
face being sketched on; and, with **Distant Edges** (`DistantSnapGeometry`),
to every visible body's edges projected onto the sketch plane — corners,
midpoints and runs of straight edges, and the centers of closed curves (a
hole's rim offers its center, not its facets) — then to the grid. The
Snapping settings toggle Grid, Sketch Guide Lines, Sketch Guidepoints, Face
Guidepoints and Distant Edges, and Snapping Hints name the snap. Distant
edges apply in any view, not only orthogonal ones. Missing: entity–entity
intersection points, the Show Guide Points toggle, guideline memory,
dynamic grid resolution.
**Feasibility:** snapping [mesh-kernel OK]; guide-created constraints
[needs constraint solver]

### 2.7 Notable points

**Spec:** Endpoints (linear/arc/spline elements and body edges; faces inherit
their bounding edges' points), midpoints (linear elements/edges), center points
(arcs, circular edges, rectangular faces, cylindrical/conical faces),
intersection points (two linear elements). Splines never have midpoints or
center points. Used for measurement, constraints, alignment; visibility via
Snap To settings.
**Status:** 🟡 partial — endpoints, line midpoints, rect corners, arc
endpoints, circle/ellipse/arc centers, and polygon vertices in sketch space
(`SnapEngine.snapPoints`); Measure's point-to-point mode also offers body
vertices. Missing: intersection points, face/edge-derived points as general
snap targets.
**Feasibility:** [mesh-kernel OK]

---

# 3. Constraints menu

**Menu behavior spec:** The constraints menu sits opposite the Sketch menu,
auto-opens in sketch mode, and adapts — only constraints valid for the current
selection are enabled. Apply: pick plane → select element(s) → pick constraint.
Every constraint has a Shift+letter shortcut shown beside its name when a
keyboard is attached. Drag-and-drop creation: point onto point = connected;
point onto line/curve = Coincident; point onto a line's midpoint (midpoint
shown PURPLE) = Midpoint. Constraint icons render in the modeling space
(governed by Constraint Settings); selecting an icon lets you delete it;
selecting an element highlights its constraints and vice versa.

**Status (menu + all constraint types):** 🟡 partial (Phase C tranche 1) — a
pure-Swift `ConstraintSolver` (Levenberg–Marquardt, numeric Jacobian) backs an
adaptive **Constrain** menu that enables only the constraints valid for the
current selection (`canApplyConstraint`) and applies each relation plus any
solver-moved geometry as ONE undoable step (`applyConstraint`). Applied
constraints render as tap-selectable on-canvas glyphs and list under
**Constraints** in the Items panel (Delete removes either, undoable, re-solves).
An over-constraining pick is refused with a non-blocking message rather than
corrupting the sketch. Missing (menu-level): the auto-open behavior, Shift+letter
shortcuts, drag-and-drop creation, the PURPLE midpoint hint, and the
element↔constraint highlight linking. Per-constraint status in §3.2.
**Feasibility:** [needs constraint solver] — solver shipped; the remaining
menu-behavior gaps are app code.

### 3.1 Constraint Settings

**Spec:** In the constraints menu: **Auto-constraining** toggle (OFF: only
connected endpoints/midpoints auto-created; ON: additionally Horizontal/
Vertical, Perpendicular, Tangent on arcs at endpoints, Coincident while
drawing). **Always Show Constraints** (icons for selected elements of the
active sketch), **Always Show Dimensions** (all locked dimensions shown).
**Anchored Sketch Entity**: First Selected | Last Selected — which entity stays
fixed when a constraint is applied (existing constraints override).
**Status:** 🟡 partial (Phase C). `ConstraintSettingsView` ships a constraint
settings surface, and the solver honours the auto-constrain toggles.
**Missing:** the full per-constraint-type enable/disable matrix the reference app
exposes. **Feasibility:** [mesh-kernel OK] (solver already ships)

### 3.2 The constraint set

Each: select the listed operands on the same plane → pick the constraint.

| Constraint | Operands & behavior | Shortcut | Status |
|---|---|---|---|
| Parallel | 2+ lines; constant direction | Shift+A | 🟡 |
| Perpendicular | 2 lines, 90°; need not touch — guide curves shown when apart | Shift+P | 🟡 |
| Tangent | line+curve or curve+curve; single-point touch; guide curves when separated | Shift+T | 🟡 |
| Coincident | endpoint + endpoint/line/curve/edge; also by dragging; filled-center point rendering | Shift+N | 🟡 |
| Midpoint | endpoint + line center, tracks length changes; drag onto purple midpoint | Shift+M | 🟡 |
| Concentric | arcs/circles share center | Shift+C | ✅ |
| Horizontal/Vertical | line(s) align to sketch axes (each line goes to the NEAREST axis) — or TWO POINTS, aligning the pair horizontally/vertically; auto-created when auto-constraining is on | Shift+V | 🟡 |
| Equal | equal length (lines) / equal radius (arcs, circles) | Shift+E | ✅ |
| Symmetry | two similar elements mirrored; then select a line or edge as the axis | Shift+S | 🟡 |
| Disconnect | breaks connected points; deletes Coincident/Midpoint on the point | — | ❌ |
| Lock/Unlock | fixes an element/point in place; locked points render solid blue | Shift+L | 🟡 |

**Status:** 🟡 implemented (Phase C tranche 1) — the pure-Swift
`ConstraintSolver` (Levenberg–Marquardt, numeric Jacobian) lowers each of the
above (except Disconnect) from an **adaptive Constrain menu** that
enables/disables entries per selection (`canApplyConstraint`), applying the
relation + any solver-moved geometry as ONE undoable step
(`EditorViewModel.applyConstraint`). Coincident welds endpoints (point-to-point
or nearest-corner of two lines); Horizontal/Vertical accept a line OR a point
pair; Lock pins points via the solver's fixed set. Applied constraints render
as **on-canvas glyphs** (tap-selects, Delete removes — undoable, re-solves) and
list under **Constraints** in the Items panel. An over-constraining pick is
**refused** with a non-blocking message (residual-norm conflict check) rather
than corrupting the sketch. Missing: Shift+letter shortcuts, drag-to-create
coincident/midpoint, the violet guide curves for separated operands, the
filled-center / solid-blue POINT rendering (see §2.1), auto-constrain, and
Disconnect.
**Feasibility:** [needs constraint solver] — solver shipped.

### 3.3 Make Construction / Make Regular

**Spec:** Converts sketch elements to construction (reference) geometry,
rendered DASHED; excluded from closed-profile fill/region detection. Uses:
revolve axis, symmetry axis, alignment scaffolding, references. Reverse via
"Make Regular". Construction geometry survives only the native format — X_T/
STEP/IGES exports skip all sketch elements. Bulk toggle of many lines at once.
**Status:** ✅ implemented — palette "Construct" bulk-toggles the selected
sketch entities (mixed/regular → all construction, all-construction → all
regular; one undoable `SetConstructionCommand`); construction entities
render dashed (`SketchTessellator.dashedSegments`), are excluded from
`ProfileDetector` fills, and are the PREFERRED candidates when picking a
revolve axis. Persisted per sketch with backward-compatible decoding.
**Feasibility:** [mesh-kernel OK] (a flag on `SketchEntity` + `ProfileDetector`
exclusion + dashed rendering — no solver needed)

---

# 4. Tools menu

**Body types (glossary):** the reference app distinguishes **Regular bodies**
(watertight B-rep solids), **Sheet/Surface bodies** (zero-thickness surfaces
that do not enclose volume — produced e.g. as leftovers of face deletion and
cleaned up by deleting the leftover surfaces, §4.16), **Mesh bodies**
(triangle meshes, mostly imported), and **Wireframe bodies** (curves only).
openshape3d currently models a single body kind — a triangle mesh treated as
a solid — and none of the other types.

**Documented scope limits:** the reference app supports NO swept cuts and NO feature
patterns — Pattern operates on BODIES and SKETCHES only. The documented
workaround for both gaps is the same: "pattern the tool bodies, then
Subtract" (Quick concepts pt 2; Bodies and patterns pt 1).

### 4.1 Extrude

**Spec:** Creates 3D geometry by push/pulling a face or closed sketch profile
linearly; optional draft angle tapers side faces. Workflow: Tools > Extrude →
select face(s)/profile(s) → drag gizmo arrow or type distance → optional
Boolean badge override → optional draft angle → Done (adaptive invocation:
finish by tapping empty grid). Tap on a filled profile jumps straight into
Extrude. **Automatic Boolean rules:** New Body when the result touches
nothing; Union when a face of an existing body is the source, or a profile
connected to a body is pulled away; Subtract when pushed into an existing
solid; Intersect is never automatic (Boolean badge only). Only planar
faces/profiles can be extruded. History params: Profile; Sides = One-Sided |
Symmetric; Extent = Distance | To Object (pick target face, supports "Select
Through" and an end offset) | Through All (Flip Direction); Draft Angle; Start
= From Profile | Offset (start/end offsets) | From Plane. The history card
also exposes the boolean Result, the list of bodies affected by a cut
("Subtract From" scope — bodies can be excluded), and profiles can be
added/re-picked later. Behaviors: the Union result exposes an explicit
"Union with selected bodies" TARGET list — a Union result with NO body
selected silently fails to merge (Action camera pt 3); Symmetric extent uses
per-side HALF-values (entering 60 mm yields 120 mm total — Configurable
Rack); a drag-box while the tool is active selects only fully ENCLOSED
sketch regions; dragging the extrude arrow ONTO a face attaches the distance
associatively (To Object by direct manipulation — Bracket Mount). Documented
pitfall: new sketch-pattern instances are NOT auto-included in an existing
extrusion — the profile list must be re-edited per instance (Pipe Flange
pt 1). Hotkey E.
**Status:** 🟡 partial — the core loop is real: tap a fill → Extrude mode with
numeric input; drag pull with live preview + pull arrow; nested profiles
become holes (`ProfileDetector.holes`); automatic boolean
union/subtract/new-body with coplanar-seam overlap handling
(`commitTool`); face push/pull re-extrudes planar faces
(`FaceTopology.planarFace` → `beginFacePull`). Phase A additions: **Boolean
badge** (Auto | New Body | Union | Subtract | Intersect segmented control in
the extrude bar, `BooleanOverride`); **Symmetric** sides (per-side distance,
2× total, centered on the plane); **multi-profile** — additional fills
tapped while extruding union into one solid (`extraProfiles`); validity
feedback — the pull arrow renders RED when the pending result would fail
(`isPendingValid`, spec §18); and the commit convention is unified — tapping
empty grid commits a nonzero face pull too (`selectFaceOrBody`). A cut
applies to EVERY intersected body (`commitTool`), and a Union override
touching nothing stays a separate body. Missing: draft angle, extents
(To Object / Through All), Start options, the per-body include/exclude
"Subtract From" UI list, history card.
**Feasibility:** [mesh-kernel OK] (draft + extents included); parametric
history card [needs history engine]

### 4.2 Offset Face

**Spec:** Offsets faces/bodies to adjust thickness; tangent faces are
automatically included. Works on planar AND non-planar faces (cylindrical hole
resize by push/pull is the canonical demo), modifying the body by
extending/trimming adjacent faces without new geometry. Distance Types (single
flat face only): Radius/Diameter (circular faces; full circle = symmetric
diameter change), Total (offset face + opposite face to a total thickness),
Offset (default; only option for multi-select). Documented quirk: switching
a history step's Distance Type from Radius/Diameter to Offset re-applies the
stored radius/diameter value as the offset distance ("may give unexpected
results"). Workflow: select face(s) → gizmo or numeric → Done / tap empty
grid.
**Status:** 🟡 partial (generous — there is no Offset Face TOOL; the credited
behavior is literally the same code path as §4.1's face push/pull
(`selectFaceOrBody` → `FaceTopology.planarFace` → `beginFacePull` →
`commitExtrude`), so one implemented behavior is counted under two of the
Tools-menu 🟡 entries in the summary table). The flat-face equivalence holds
only when the adjacent faces are PERPENDICULAR to the pulled face:
`commitExtrude` unions/subtracts a straight prism built from the face
outline, which diverges from a true face offset (which extends/trims slanted
neighbors) on any non-prismatic surround. Missing: non-planar faces
(cylinder/cone/sphere),
tangent-face propagation, adjacent-face trimming (we add/cut a prism instead
of extending neighbors), Radius/Diameter and Total distance types,
multi-face offset.
**Feasibility:** planar subset [mesh-kernel OK]; true offset with adjacent-face
extension/trimming and curved faces [needs B-rep kernel]

### 4.3 Chamfer/Fillet

**Spec:** One tool: drag edge arrows INTO the body = chamfer, AWAY = fillet.
Chamfer types: Auto (equal setback; 45° on a right edge) and 2-distance.
Fillet default: circular cross-section, G1 tangent; FIXED radius (a single
arc) or VARIABLE radius (multiple arcs with different radii along the edge);
Radius or Chordal (chord width) sizing; 3+ edges meeting → Corner = Rolling
Ball (default) | Setback. Interaction rules: selection auto-propagates along
tangent-connected edge chains (filleting 2 edges of a chain rounds the WHOLE
chain); all edges in one fillet feature share a SINGLE radius — different
radii require separate fillet features; cross-body restriction — an edge
between two separate bodies fillets only one body, Union first (Dock cleat
pt 1); secondary fillets crossing a primary must be SMALLER than the primary
or the corners break (Primary and secondary fillets); edit-mode edge
selection is additive WITHOUT Shift.
Settings: Continuity G1 | G2 (G2 exposes a Curvature value), Profile slider
(-1 flat … 1 sharp, Magnitude label; non-default loses the radial dimension),
Overflow = Auto | Cliff | Smooth | Notch, Include Tangent Edges toggle,
Y-Shaped Blend toggle. Existing fillets are editable by selecting the face
(Edit) or from History (including adding more edges to one step). Hotkey F.
Zebra analysis recommended for continuity checks.
**Status:** 🟡 partial (Phase E tranches 1–3). Mesh-domain chamfer AND fillet
ship: multi-edge selection, live preview rendered in place of the source body,
drag-to-size arrow with red/blue validity, and `FeatureKind.chamfer/.fillet`
nodes so the blend is parametric and re-editable. Covered by
`KernelBlendTests`, `FeatureBlendEvalTests`, `BlendUITests`.
**Missing:** tangent-chain auto-propagation, concave edges (material-removal
only), best-effort corners where 3+ blended edges meet, one body per feature,
variable-radius/G2, and a prismatic quarter-round cross-section rather than a
true rolling ball.
**Feasibility:** [needs B-rep kernel] for the missing items — `BRepFilletAPI`
is goal G1 in `MODELING_PARITY_GOALS.md`. NOTE: a blend currently drops the
`Body.brep`, so filleting an analytic cylinder reverts it to a faceted mesh.

### 4.4 Shell

**Spec:** Hollows a solid to a uniform wall thickness by removing selected
face(s): select face(s) to remove → gizmo/numeric wall thickness → Done.
Whole-body mode: selecting the ENTIRE body (from the Items list, no face)
cores it out hollow with NO opening (Reverse Engineering an STL). Live
validity feedback: while dragging, the thickness arrow renders BLUE while
the result is valid and turns RED — with a top-of-screen "operation failed
because the resulting body wouldn't be valid" warning — outside the bounded
valid thickness range (Troubleshoot geometric errors). History params:
Target face, Thickness. Order matters with fillets (fillet
before shell → inside follows the fillet). Hotkey H.
**Status:** 🟡 partial (Phase E tranche 4). Hollow-a-body ships: tap faces to
open them, whole-body mode when no face is picked, thickness drag with
validity feedback, and a parametric `FeatureKind.shell` node. Covered by
`KernelShellTests`, `FeatureShellEvalTests`, `ShellUITests`.
**Missing:** correctness on CURVED walls (the mesh approach insets a planar
face outline, which is exact only for prismatic bodies), Offset Face on curved
faces, and Radius/Diameter + Total-distance thickness types.
**Feasibility:** [needs B-rep kernel] for the general case —
`BRepOffsetAPI_MakeThickSolid` is goal G2 in `MODELING_PARITY_GOALS.md`.

### 4.5 Loft

**Spec:** Interpolates a body through cross-section profiles — 2D body FACES
and/or closed sketches on separate planes (e.g. lofting between two faces of
revolved bodies); selected in connection order when >2 — with optional guide
curves that must intersect every cross-section, draggable Connection Points
(twist/alignment control), and Periodic Loft (blends first/last). Start/End
tangent continuity and bulge are adjustable via draggable on-screen handles
at each end. History
params: Profiles, Periodic on/off, Guides, Start/End Tangent Continuity =
None | G1 | G2 with Magnitude values. Curve-network workflow: rail splines
coincident to profile intersection points; editing rails/profiles live-updates
the loft.
**Status:** 🟡 partial — profiles-only loft: with a profile armed for
extrude, "Loft" seeds it as section 1 and taps on more profile fills (any
sketch plane) append sections in tap order, with a live translucent
preview and section counts in the pill/bar; commit lofts through the
sections (holes carried per section, `SweepLoftKit.loft`) and runs the
shared automatic-boolean pipeline; coplanar-only section sets are rejected
with guidance. Missing: body FACES as sections, guide curves, Periodic,
tangent continuity/bulge handles, live updates.
**Feasibility:** profiles-only loft [mesh-kernel OK] (Euclid `Mesh.loft`);
guide curves/continuity/periodic [needs B-rep kernel] for exactness; live
updates [needs history engine]

### 4.6 Union

**Spec:** Merges overlapping bodies. Select bodies → optional Keep Originals →
Done. In History the LAST selected body becomes Target, the rest Tools; the
step's Type dropdown can switch Union | Subtract | Intersect; Keep Target /
Keep Tool toggles. Keep Originals Off absorbs originals; On keeps them and adds
the merged result as a new body. Hotkey Cmd+U.
**Status:** 🟡 partial — two-body union via palette arm-then-tap flow
(`armBoolean` → `pickingBooleanTool` → `runBoolean`; async, cancellable,
watertight-healed in `KernelOps.boolean`). Missing: multi-body selection,
Keep Originals, target/tool badges, history card with type switching, no
overlap validation UX beyond an error alert.
**Feasibility:** [mesh-kernel OK]

### 4.7 Subtract

**Spec:** Removes the volume of tool bodies from target bodies (≥2 overlapping
bodies). Targets highlight PURPLE with a "+" badge, tools BLUE with a "−"
badge; tapping a badge toggles the body's role. Keep Originals options: All |
Modified Bodies | Removed Bodies | None — also editable later in History.
Hotkey Cmd+B. Subtract can fail ("operation failed"); a different overlapping
tool body is the documented fallback. Disjoint-result naming: a Subtract that
produces disjoint regions yields star-suffixed sibling bodies ("Body 2" and
"Body 2*"); mirrored/patterned copies likewise get suffixed names (Measure
precise volume; Mirror and union bodies).
**Status:** 🟡 partial — two-body subtract works (same pipeline as Union);
first selection is target, second tap is tool. Missing: role badges/ swapping,
multi-select, all four Keep Originals modes (originals are always consumed),
history editing.
**Feasibility:** [mesh-kernel OK]

### 4.8 Intersect

**Spec:** New body from the shared volume of overlapping bodies; same
badge/role UX as Subtract; Keep Originals Off (default) keeps only the result.
Hotkey Cmd+I.
**Status:** 🟡 partial — two-body intersect works via the same flow; same gaps
as Subtract.
**Feasibility:** [mesh-kernel OK]

### 4.9 Split Body

**Spec:** Divides a solid into parts WITHOUT removing material. Select bodies
to split (blue + badge) → select splitting tools: construction plane, grid
plane, sketch profile, another body's face or coplanar edges, an image, or one
of the body's OWN faces. Tools are projected through the bodies (no contact
needed); multiple tools cut simultaneously; connected same-plane sketches merge
into one splitting surface. Keep Originals toggle. History params: Bodies to
Split, Split With, Keep Originals.
**Status:** 🟡 partial — one body, one cutter: palette "Split" on a selected
body arms a cutter pick (world/construction plane tiles shown); tapping a
plane tile splits by half-space CSG, tapping a sketch profile fill splits
by a through-extruded cutter (`SplitKit`); the two halves land as
"<name> A" / "<name> B" in ONE undo step (Replace + Add composite — undo
is the Keep Originals path), both selected. Missing: multiple bodies,
multiple simultaneous cutters, own-face/other-face and image cutters,
Keep Originals toggle.
**Feasibility:** [mesh-kernel OK] (plane/extruded-profile splitting via CSG
with half-spaces/cutter solids; curved-face splitting tools are harder but
possible with thickened cutters)

### 4.10 Revolve

**Spec:** Axially symmetric solids by rotating a profile (closed sketch or
face) around an axis (grid axis, construction axis, sketch line, or linear
edge). Default 360°, any angle (numeric field supports calculator input, e.g.
360×4 for multi-turn); nonzero Height/Elevation makes helical bodies (springs,
threads — every 360° = one revolution; too little vertical travel yields a
self-intersecting-body error). Same automatic Boolean rules as Extrude;
Boolean badge for overrides. Selection flow: profile + Shift-click axis →
Revolve in adaptive menu. History params: Profile, Axis, Angle, Elevation.
Hotkey V.
**Status:** 🟡 partial — select a profile fill → "Revolve" in the extrude
bar → pick a sketch line or world axis (`pickingRevolveAxis` mode) → drag or
type the angle (default 360°, partial wedges stitched manually,
`KernelOps.revolve`); commits through the same automatic-boolean pipeline
and Boolean badge as Extrude; profiles crossing the axis are rejected.
Missing: linear-edge/construction axes, Shift-click selection flow, helical
Elevation, history params.
**Feasibility:** full + partial revolve [mesh-kernel OK] (Euclid `Mesh.lathe` +
wedge intersect); helical revolve [mesh-kernel OK] (swept mesh construction)

### 4.11 Sweep

**Spec:** Extends a profile (closed sketch or face) along a path/spine (sketch
elements or body edges) for pipes, cables, handles, rails. Best practice:
profile positioned at the path start; sharp path corners can self-intersect —
fillet the path. Path selection: double-clicking a sketch line selects the
whole tangent-connected chain as the path (Custom glassware); single clicks
add path segments one by one. A "self intersect" failure is also fixed by
adding constrained guide/mid lines to the path sketch (Water bucket).
Adaptive tip: select profile AND all spines before invoking.
History params: Profile, Path, Profile Position = Auto | Path intersection |
Closest point | Closest endpoint; Orientation = Normal to path | Parallel to
profile; Twist (angle along path); Scale (size along path); Corner type =
Mitre | Round. Hotkey W.
**Status:** 🟡 partial — with a profile armed for extrude, "Sweep" arms a
path pick: single taps chain open sketch lines/arcs (across sketches/
planes) into the spine — the first segment auto-orients toward the
profile, later segments must join the spine end — with a live preview and
segment counts in the pill/bar; commit sweeps the profile (holes included)
along the spine (`SweepLoftKit.sweep`) through the automatic-boolean
pipeline; empty-space tap commits like extrude. Missing: body edges as
paths, double-tap whole-chain path selection, Profile Position /
Orientation / Twist / Scale / Corner params.
**Feasibility:** [mesh-kernel OK] (Euclid `Mesh.extrude(along:)`; twist/scale/
corner options are mesh-sweep math)

### 4.12 Replace Face

**Spec:** Extends or trims selected face(s) to match another face. Faces to
replace highlight blue, replacing face purple; badge tap swaps roles; Flip
Alignment toggle extends to the other side. Works on complex non-planar faces
(imported or native).
**Status:** 🟡 partial — `ReplaceFaceKit` covers the planar-face-to-parallel-
plane case, which is both directions of the spec's "extends or trims": the
material between the face and the target plane is the prism swept by the
face's own outline, fused for an extend and cut for a trim. `plan` works out
which and by how much (Flip Alignment inverts it), and after `apply` the face
sits exactly on the target plane with the rest of the body untouched. A face
whose outline the picker hands back as a keyhole (a drilled top) sweeps its
real area, so extending does not plug the hole. Covered by `ReplaceFaceTests`.
**Refused rather than approximated:** a non-parallel target — the gap varies
across the face, so no single prism describes it — and a target coincident
with the face.
**Missing:** the blue/purple selection UI with its role-swap badge, non-planar
and non-parallel targets, and multi-face selections.
**Feasibility:** [needs B-rep kernel] for the general case; the planar-
parallel case is [mesh-kernel OK] and ships.

### 4.13 Offset Edge (3D)

**Spec:** From a 3D body: choose Single | Chain, select edge(s), gizmo sets
offset direction and distance; output is sketch geometry in an auto-created
sketch on the relevant plane/face. History param: Plane.
**Status:** 🟡 partial — `EdgeOffsetKit` implements the geometry for
planar-face edges, both selection modes: **Chain** offsets the face's whole
outer boundary as a closed, mitred loop; **Single** offsets just the tapped
segments as open polylines (a pick snaps to the nearest boundary segment, and
picks are emitted in outline order so adjacent ones stay connected). Sign
follows the sketch tool — positive grows outward on a CCW outline, negative
inward — and an offset that consumes the face reports failure instead of
emitting a flipped loop. The output is hosted on the face's OWN plane
(`EdgeOffsetKit.plane(of:)`), so it lands back on the face it came from.
Covered by `EdgeOffsetTests`.
**Missing:** the tool entry point and drag gizmo, auto-creating the sketch to
receive the output, the history node with its Plane param, and offsets of
edges on curved surfaces.
**Feasibility:** [mesh-kernel OK] for planar-face edges — confirmed;
curved-surface edge offsets [needs B-rep kernel]

### 4.14 Project (Tools)

**Spec:** See 1.13 — same tool, 3D entry point. Additional 3D uses: project a
body → 2D outline symbol; face → engraving; edges → reference distances; merge
same-plane sketches into one; project onto non-planar faces (edges only);
edge projections split the target surface (per-region materials, embossing).
**Status:** 🟡 partial — this IS §1.13's tool, and its 3D entry point is
exactly what ships there: tap a visible BODY and its feature edges flatten
onto the active sketch plane as editable line entities in one undo step
(`ProjectionKit.project`, `projectTappedBody`). That covers the body → 2D
outline and edges → reference-geometry uses. Missing (as §1.13): face →
engraving, non-planar targets, same-plane sketch merging, and edge projections
splitting the target surface into regions.
**Feasibility:** as 1.13

### 4.15 Wrap & Emboss

**Spec:** Maps 2D sketch profiles onto cylindrical or conical faces preserving
surface-area dimensions (no stretch — unlike Project's linear cast). Select
profiles → select a SINGLE cylindrical/conical target face → gizmo position +
depth → Done. History params: Items to Wrap, Face to Wrap Onto, Emboss depth
(positive raised / negative engraved), Rotation (about own center), Center
(alignment origin on the target).
**Status:** 🟡 partial — `WrapKit` implements the mapping and the emboss
solid. The no-stretch property holds exactly: profile x is treated as ARC
LENGTH and y as axial distance, so a 40 mm-wide profile is 40 mm of surface at
r = 8, 20 or 100 (unlike Project's linear cast), and a full circumference of
profile closes back on its own start. Rotation and Center (alignment origin)
are honoured, and a picked `CylindricalFace` converts straight into a target.
`embossSolid` returns a closed mesh to fuse (positive depth = raised) or
subtract (negative = engraved); its volume matches the analytic wrapped-slab
value A·|d|·(1 + d/2r) — signed, since a raised slab's outer face is longer
than its base while an engraved one's inner face is shorter — to within 1%,
and fusing a boss onto a real cylinder body adds exactly that much.
The solid is built in angular BANDS: a single triangulation would chord
straight through the cylinder wherever a facet spans a wide angle and quietly
lose volume, so each band is clipped, triangulated and lifted separately, with
no wall on the interior cuts so the bands tile into one manifold.
Covered by `WrapEmbossTests`.
**Missing:** the tool UI (profile/face selection, position + depth gizmo), the
history node, and conical targets — the mapping generalises but is not
written.
**Feasibility:** [mesh-kernel OK] for cylinders — confirmed; the band
construction is what makes the mesh approximation stable.

### 4.16 Delete Face (direct modeling)

**Spec:** Select a face — or a Shift-selected chain of faces — and press
Delete: the feature (hole, pocket, boss) is removed and the surrounding
surfaces HEAL automatically to re-close the body. Canonical uses: removing
holes/pockets when adjusting components; simplifying molds ("Lampshade
positive mold") and dies. Companion workflow: Offset Face a redundant
feature to nothing, then delete the leftover surfaces. Deletions that cannot
heal leave sheet/surface bodies (see the §4 body-types intro).
**Status:** 🟡 partial — the healing engine ships as a feature-graph node,
`.deleteFace(body:faces:)`, evaluated through OCCT's `BRepAlgoAPI_Defeaturing`
(`evalDeleteFace`). Persisted `FaceRef`s re-resolve against the input body on
every rebuild — including CYLINDRICAL faces, so deleting a hole's wall is one
tap — and the surrounding surfaces extend to re-close the solid (a Ø4 hole
deleted from a 10 mm box heals back to exactly six planar faces and its full
1000 mm³). Failures are reported, never swallowed: an unresolvable face, an
empty selection, or a set of neighbours that cannot close errors the node and
leaves the body untouched. Covered by `DeleteFaceEvalTests`.
**Missing:** the tap-a-face-then-Delete gesture in the viewport, Shift-chain
face selection, and the sheet/surface-body fallback for deletions that cannot
heal (today those simply error).
**Feasibility:** [needs B-rep kernel] — confirmed; this is B-rep-only on
purpose, since healing means EXTENDING adjacent surfaces and a mesh has no
surfaces to extend.

### 4.17 Imprint Edge

**Spec:** Imprint a sketch's edges onto the faces of a body: each face the
sketch lies on is split along its curves, so a region of a face becomes a
face of its own — push/pull it into a boss or a pocket, offset it, or give it
its own appearance — without first building and subtracting a cutter body.
**Status:** 🟡 partial — Modify ▸ Imprint Edge (and the `model.imprint`
command): select one body, choose the tool, tap the sketch (a fill or any of
its curves). The kernel splits the faces with `BRepAlgoAPI_Splitter`, keeping
lines, arcs and fit splines exact (`ImprintKit`, `OCCTKernel.imprintResult…`),
and records an `.imprint(body:sketches:)` history node that replays when the
sketch or anything upstream changes. The render mesh carries a per-triangle
face channel (`RenderMesh.faceRegions`, saved as a trailer on the mesh blob),
so picking stops at the imprinted line and the line draws as an edge. Pushing
a region in cuts a pocket the shape of the region: an inward push/pull now
subtracts the face's own prism instead of slicing the body at the moved plane
(which also fixes pushing one face of a stepped part down). A boolean keeps
the target's coplanar seams, so pulling one imprinted region leaves the
others in place. The sketch auto-hides once used. Agent op `feature.imprint`.
Covered by `ImprintTests`, `ImprintUITests`; on the web by
`scripts/imprint-smoke.mjs`.
**Missing:** imprinting body edges (not only sketches); projecting a sketch
that is not on the face (the curves must lie in the face); curved faces are
split but only planar regions push/pull; an imprinted face is a mesh-path
face for ops that have no B-rep route (move/scale/rotate face).
**Feasibility:** [needs B-rep kernel] — done on OCCT.

---

# 5. Transform menu

### 5.1 Move/Rotate (gizmo)

**Spec:** The gizmo has: a **center** (rotation center + orientation control;
draggable; SNAPS to axes, faces, edges, sketch profiles, construction geometry
to re-anchor — e.g. drop it on a circle to rotate about that circle's axis);
**arrows** (linear + rotational; drag = dynamic move, click/select = numeric
entry via the dimension label); **tiles** (planar 2-axis drag); **dimension
labels** (hover/tap to type exact values); **Copy badge** (each drag while
active creates a copy; stays on for multiple copies; a 0-net move duplicates
in place); **Link badge** (off = copy is unlinked from History, recorded as
"Unlinked Copy"). Copy propagation semantics: LINKED copies inherit edits
made BEFORE the copy step in history but not after; UNLINKED copies are
free-floating "Unlinked Copy" entries movable anywhere in the timeline,
accept direct edits, never update from the source, and deleting the entry
removes the bodies (Quick concepts pt 3; Loft/Sweep concept tutorial; Action
camera pt 1). Auto-orientation option aligns gizmo axes to selected
geometry — availability rule: it appears ONLY when the tool is invoked from
the Transform menu, NOT when implicitly activated by selecting a body. The
gizmo also auto-centers on circular faces (the rotate widget lands on the
circle center — Floor fan), which is distinct from manual center
re-anchoring. Moves/rotations are recorded as history steps whose target-body
list can be edited later. Hotkey M. Model-aware dimension labels show total body
dimensions during direct face pulls, not just deltas.
**Status:** 🟡 partial — full translate + rotate gizmo: XYZ arrows,
XY/YZ/ZX plane tiles, and X/Y/Z ROTATION RINGS with axis/plane/ring-
constrained drag math (`GizmoPart` ring cases, `GizmoDragSession.
rotationDelta`, quaternion-multiplying `updateTransform`); tapping an arrow
(not dragging) opens exact-distance entry in the numeric bar
(`beginAxisDistanceEntry` → "Move X/Y/Z" field); the **Copy badge** chip
duplicates the selection in place before the next drag (`copyOnDrag`,
`AddBodyCommand` clones); undoable via `TransformBodiesCommand`. Highlight
is drag-time only (no hover recognizer). **Auto-Orient:** an Orient badge
(shown when the selection has a frame of its own — a turned body, a face
picked for Move, an image or a sketch selection) lines the gizmo's arrows,
tiles and rings up with that frame (`GizmoBasis`); hit tests, drags, typed
distances and angles then run along those axes, and the frame holds still
for the length of a drag. The Reposition badge moves the gizmo's centre.
Missing: center snapping to geometry (re-anchoring is a free drop), Link
badge, model-aware totals, auto-centering on circular faces.
**Feasibility:** [mesh-kernel OK]; history integration [needs history engine]

### 5.2 Translate

**Spec:** Point-to-point precise move: shift sketches, sketch profiles, and
bodies from one specific point to another; start and end points snap to grid
points, edges, and vertices. Copy option duplicates instead of moving.
History params: Target Bodies/Faces/Edges, Start Point, End Point, Copy
toggle. Hotkey N.
**Status:** 🟡 partial — bodies only: palette "Translate" on a selection,
then two taps — source snap point, destination snap point (body vertices
and sketch notable points first, ground-grid intersections as fallback;
hidden items excluded; cross markers at picks) — and the selection shifts
by the exact delta as one undoable step titled "Translate". Escape/Cancel
in the pill exits. Missing: sketch/profile targets, Copy option.
**Feasibility:** [mesh-kernel OK]

### 5.3 Rotate Around Axis

**Spec:** Rotate sketches/closed sketches/faces/bodies around a selected axis
(line + face selection surfaces the tool in the adaptive menu). Workflow:
select items → Next → select the axis (construction axis, sketch line, or
linear edge) → drag the rotation gizmo or type an angle → Done. Dragging
snaps in 5-DEGREE increments; finer values (e.g. 1.5°) are typed into the
numeric field. Copy badge rotates a duplicate. History params: Targets,
Axis, Angle (numeric), Copy.
**Status:** 🟡 partial — bodies only: palette "Rotate" on a selection, then
tap a sketch line or an X/Y/Z pill button for the axis; drags scrub the
angle in 5° steps with a live preview, the numeric field takes exact fine
angles, Apply/empty-tap commits one `TransformBodiesCommand` titled
"Rotate" (cancel restores the pre-tool transforms). Missing: construction
axes and linear body edges as axes, the on-axis rotation gizmo, Copy
badge.
**Feasibility:** [mesh-kernel OK]

### 5.4 Scale

**Spec:** Proportionally resizes sketches, faces, edges, bodies. Type menu —
two modes: **Uniform** (single center-point handle; the scale CENTER is
movable, e.g. to the origin, before dragging) | **Non-uniform** (gizmo at the
center with per-axis handles; also reachable as "Scale - Non-uniform" via
Command Search). Copy badge (BLUE when active) scales a duplicate. Commit by
tapping empty grid. Face/edge scaling semantics: uniform Scale on a swept
body's END face tapers the cross-section along the sweep (Organic Chair).
Used to calibrate imported reference images against a dimensioned line.
History params: Scale X/Y/Z, Uniform toggle, Copy. Hotkey S.
**Status:** 🟡 partial — uniform scale only: palette "Scale" on a selection
opens a factor field; committing multiplies each selected body's uniform
scale about its pivot, undoably (`beginScaleEntry`/`commitScale` →
`TransformBodiesCommand` titled "Scale"); the Copy badge (blue when
active) scales duplicates instead, and tapping empty grid commits the
pending factor per spec. Missing: drag handles, movable scale center,
Non-uniform mode, face/edge scaling.
**Feasibility:** [mesh-kernel OK]

### 5.5 Align

**Spec:** Positions parts together by mating snap points. Valid selections:
planar/spherical/conical faces, sketches, construction planes/axes, circular
edges and circular sketches, linear sketch elements/edges; two faces from
different bodies surface Align in the adaptive menu. PURPLE snap points
appear on valid geometry — drag a dot onto another dot to mate. After
mating, the gizmo adjusts the result (rotate about the mate center, linear
move, planar move); a Flip badge rotates 180°. Snap-to-likely-positions
while dragging: aligned vertices, collinear edges, coplanar arcs (with a
"coplanar arcs" snapping hint), coplanar faces, parallel edges. Selecting
two cylindrical faces auto-centers them COLLINEARLY (Parametric Clamp). The
relation is static — no persistent mates (the reference app has no native
assemblies). History param: Target Body.
**Status:** 🟡 partial — vertex-onto-vertex mating: palette "Align" (needs
≥2 bodies), tap a snap point on the body to move, then a point on another
VISIBLE body (hidden bodies never pick); the first body translates so the
points coincide, one undo step titled "Align". Missing: purple snap-point
rendering on faces/edges/centers, post-mate gizmo + Flip badge,
likely-position snapping, cylindrical auto-collinear centering.
**Feasibility:** [mesh-kernel OK]

### 5.6 Mirror

**Spec:** Mirrors any sketch, face selection, or body across a mirror plane
(construction plane, world plane, or planar face). Selecting a construction
plane surfaces Mirror; then select the items. Badge UX: selected items
highlight BLUE with a Mirror badge; the mirror plane highlights PURPLE with
a target badge; tapping a badge toggles the role. Keep Originals supported;
mirrored FACES create the feature symmetrically without redoing sketches;
mirrored sketches gain symmetry constraints (moving one side updates the
other); a mirrored construction plane follows its original. Mirrored body
halves remain two SEPARATE bodies with a visible seam until Union (Bodies
and patterns pt 2); mirrored copies get suffixed names (§4.7). History
params: Target Bodies/Faces, Plane, Keep Originals toggle.
**Status:** 🟡 partial — body mirror: palette "Mirror" on a selected body
lists the world planes plus any construction planes; picking one reflects
the mesh across it (winding flipped, `KernelOps.mirror`) and adds the
result as a new body, keeping the original (Keep Originals always on,
`mirrorSelection`). Missing: sketch and face-selection mirror, blue/purple
role badges, Keep Originals toggle, constraint-linked sketch symmetry.
**Feasibility:** body/sketch mirror [mesh-kernel OK]; constraint-linked sketch
mirror [needs constraint solver]; face-feature mirror [needs B-rep kernel]

### 5.7 Pattern (3D — bodies & sketch profiles)

**Spec:** **Linear**: a real linear pattern of bodies/sketch profiles along
one, two, or THREE axes; per-direction Total Distance | Spacing Distance and
Quantity badges; drag the center handle onto a sketch line to pattern along
that arbitrary direction (Staircase). History params: Definition dropdown,
Quantity, Distance. **Circular**: pattern of bodies about a movable center
node (snaps to geometry centers; handles rotate/pattern about any axis
through the node); angle (e.g. 360°) + count; per-instance Uniform |
Rotated. Patterned bodies are auto-grouped into an Items Manager FOLDER;
instances are listed/selectable under the pattern feature, and a body can
later be pulled out of the pattern group; a pattern result folder works as a
one-click Subtract TOOL set (Floor fan). Scope rule: Pattern operates on
bodies and sketches only — there are NO feature patterns (see the §4 scope
limits; workaround: pattern the tool bodies, then Subtract). SKETCH PROFILES
can also be patterned in 3D — doing so auto-creates the sketch pattern
constraint (§2.5) linking the instances. Patterned copies get suffixed
names (§4.7).
**Status:** 🟡 partial — static instances: palette "Pattern" on a selected
body opens the pattern bar (Linear: X/Y/Z axis + spacing; Circular: axis
+ total angle + count, instances rotated) with translucent ghost
previews; Apply adds count−1 copies as ONE CompositeCommand ("Pattern" in
undo) with suffixed names (Box 2, Box 3, …), all instances selected.
Sketch profiles pattern in-plane per §1.11. Missing: 2-/3-axis linear
grids, Total-distance definition, draggable direction/center handles onto
sketch lines, movable circular center, Uniform orientation, Items Manager
pattern FOLDER grouping and folder-as-Subtract-tool, live re-editing.
**Feasibility:** static instances [mesh-kernel OK]; editable pattern group
[needs history engine]

---

# 6. Insert / Construct menus

### 6.1 Construction plane

**Spec:** Add > Construction Plane — the corpus documents SEVEN plane tools:
**Offset** (select any flat input — plane, face, sketch → Next → drag/type
offset → Done); **Midplane** (select two faces/planes → plane centered
between them; used constantly in the DFM tutorials); **Perpendicular to Edge
(at point)** (select edge → select reference point along it — position
draggable/not critical); **Through Edge at Angle** ("Along edge at angle":
select an edge/line plus a reference face/plane, set the angle — the
angled-plane workhorse of the robotic-arm and frame tutorials); **Parallel
to Face at Point** (plane through a picked point, parallel to the selected
face); **3 Points** ("Add Plane - 3 Points" via Command Search); **Along a
spline** (offered when a spline is selected — plane rides the curve "like a
roller coaster", placed at e.g. the midpoint for Sweep profiles); plus
**Mirrored** across a world plane (follows the original). Every plane type
has an editable **Size** parameter; per-type History params: Face,
Point #1–3, Edge, Angle (plus Offset distance where applicable). Plane
icons can be visually scaled down. Sketches attached to a plane follow it
parametrically (offset edit moves plane + sketch).
**Status:** 🟡 partial — **all seven plane tools ship (2026-10-12).**
Construct ▸ Plane in the palette lists Offset Plane, Midplane, Plane Through
3 Points, Plane on Curve at Point, Plane Perpendicular to Edge at Point,
Plane Through Edge at Angle and Plane Parallel to Face at Point (also in
Command Search as "Add Plane - …"). Each construction declares typed pick
slots (`PlaneConstruction.slots`: point / face / edge / curve) and the bar
prompts for the next one ("Tap a point (2 of 3)"), switches construction from
its menu, and carries the one parameter that construction has — Offset's
distance, Through Edge's angle, On Curve's position along the curve (set from
the tap, adjustable in %). Faces include existing construction planes;
points snap to corners and sketch points, else land on the tapped surface or
grid; edges and curves take the tapped edge's smooth chain, so a tessellated
arc comes back whole. A face selected beforehand seeds face-first
constructions. Midplane of two parallel faces sits halfway; of two meeting
faces it is their mirror plane. The geometry is pure
(`ConstructionPlaneKit`, `ConstructionPlaneKitTests`); end-to-end in
`ConstructionPlaneUITests`. The face-pull "Offset Plane" in the face bar
still works as before. Committed as an undoable `AddConstructionPlaneCommand`
titled with the construction, persisted, usable as a sketch and mirror plane.
**Missing:** the Size parameter, Mirrored planes, and parametric following
(planes don't yet re-derive when their references move).
**Feasibility:** planes themselves [mesh-kernel OK]; parametric following
[needs history engine]

### 6.2 Construction axis

**Spec:** Add Axis — the corpus documents FIVE axis tools: **Axis of
Cylinder/Cone** (select a cylindrical/conical face → axis through its
center); **Axis Through 2 Points**; **Axis Through 2 Planes** (intersection
line of two planes/planar faces); **Axis Along Edge**; **Axis Perpendicular
to Face at Point**. All parametrically adjustable later; History param:
Length (plus the defining references). Adaptive "Add Axis" shortcut: with a
valid selection the adaptive menu offers Add Axis directly, skipping menu
steps. Axes serve Revolve, patterns, and transforms.
**Status:** 🟡 partial — **axes are now first-class document geometry
(2026-08-27).** `ConstructionAxis` carries identity, name and visibility,
lives on `DesignDocument.axes`, persists through `PersistedAxis` (added to
the schema as a defaulted relationship, the same lightweight-migration route
`PersistedFeature`/`PersistedVariable` took — verified against a 95-project
store), renders as a dashed reference line, and appears in Items with
eye/rename/zoom/delete. An **"Axis" palette tool** creates them, and an axis
LYING IN the sketch plane is now a valid **Revolve** operand.

Rather than a five-way type menu, the tool DERIVES the construction from what
you tap — the manual's own adaptive route ("pre-select an element that will
be used to define the axis, then select Add Axis"). Tap a round face → Axis
of Cylinder/Cone (from `FaceTopology.cylindricalFace`'s fitted axis); a flat
face → Perpendicular to Face; two flat faces → Through 2 Planes; a linear
edge → Along Edge. The bar names the derived construction, which is what
makes the inference legible. `EditorViewModel.deriveAxis` is a pure static so
it is unit-tested without a view model (`ConstructionAxisDeriveTests`);
end-to-end coverage in `ConstructionAxisUITests`.
**Construct ▸ Axis menu (2026-10-12).** The palette's Axis entry is now a
menu: **Automatic** (the derivation above) plus all five constructions by
name — Through 2 Points (snap-point picks), Through 2 Planes, Cylinder/Cone,
Along Edge, and Perpendicular to Face **at the tapped point** (snapping to a
corner under the finger). An explicit entry reads taps only as its own
references and counts them in the bar ("Tap a flat face or plane (1 of 2)");
the bar's menu switches construction. Also in Command Search as
"Add Axis - …".
**Missing:** Length is editable at creation but is not yet a History
parameter (that is G8); axes are not yet operands for circular pattern /
rotate.
**Feasibility:** [mesh-kernel OK] — remaining work is app/UI, not geometry.

### 6.3 Insert Image (reference images)

**Spec:** Insert > Image (File menu desktop / More menu iPad / Dashboard
import; iPad can capture with camera): place, then gizmo to scale/move/rotate;
Opacity slider (also editable later from the Items Manager percentage) for
tracing; align to a plane; calibrate scale against a dimensioned sketch line
using Move + Scale with a re-anchored center. Formats: PNG, JPG, single-page
PDF, TIFF, BMP, ICO, RAW, GIF (static). Images can also be splitting tools for
Split Body.
**Status:** 🟡 partial — toolbar Import → "Image from Photos…" / "Image from
Files…" (PNG/JPEG): the picked picture arms a plane pick (world/construction
tiles; anywhere else defaults to ground) and lands as a textured quad sized
to ~50 mm max dimension with aspect preserved (`InsertedImage`, persisted).
Tapping the quad selects it: move gizmo plus an image bar with an Opacity
slider, size field (aspect-preserving), Done and Delete; images list in the
Items Manager with rename/visibility/delete and full undo
(`Add/Update/RemoveImageCommand`). Missing: rotation on the plane, camera
capture, PDF/TIFF/BMP/ICO/RAW/GIF, calibrate-against-dimension flow, and
images as Split Body cutters.
**Feasibility:** [mesh-kernel OK] (textured quad + renderer work)

### 6.4 Insert File (import into project)

**Spec:** Insert > File: imports a supported CAD/mesh file into the current
project; reposition with Move/Rotate or Translate afterwards. Non-native
formats arrive as one "Import" history step (with an editable settings control);
STEP preserves assembly hierarchy as nested folders.
**Status:** 🟡 partial — importing into the open project ships via the
toolbar Import menu (STEP, OBJ, STL, DXF, reference images — see §12.1); an
imported body lands as a normal body and can be repositioned with
Move/Rotate like any other. Missing: the Insert > File entry point itself,
the single editable "Import" history step with its settings control, and
STEP assembly hierarchy as nested folders.
**Feasibility:** STL/OBJ/3MF [mesh-kernel OK]; STEP/IGES [needs B-rep kernel];
see §12.

### 6.5 Insert Project

**Spec:** Insert > Project imports another native project from the Dashboard
into the current one INCLUDING its full history — its feature steps appear
individually in History and stay editable (used to insert a motor reference
model in the Wall Clock tutorial).
**Status:** 🟡 partial — `ProjectMergeKit.insert` merges another document
into the open one WITH its history: the guest's feature nodes are appended, so
they appear individually in History, still evaluate, and stay editable (a test
edits an inserted step and watches the inserted geometry rebuild). Every
identity — feature, body, sketch, construction plane, sketch entity — is
re-minted and every reference rewritten in step, including sketch constraints,
dimensions and §2.5 pattern links; inserting a project INTO ITSELF produces
two independent copies rather than cross-wiring the history, which is the
silent-corruption case two template-derived projects would otherwise hit. A
translation offsets the incoming geometry so it does not land inside the host,
and a clashing variable name keeps the HOST's value (its formulas depend on
it) and is reported via `droppedVariableNames` rather than swallowed. The
host's rollback marker extends so inserted steps do not arrive rolled back.
Covered by `ProjectMergeTests`.
**Missing:** the Insert > Project UI and Dashboard picker, and nesting the
inserted steps under their own History folder.
**Feasibility:** geometry merge [mesh-kernel OK]; history merge — confirmed
possible on the existing feature graph, no new engine needed.

### 6.6 Variables & expressions

**Spec:** Create from a dimension label ("X+" icon → "Create Length 1 = 40"),
from Add > Variable (Number type for quantities), or Shift+Cmd+V. The
Insert > Variables panel flow: enter rows as "Name = Value"; the panel STAYS
OPEN for adding several in a row. Naming rules: alphanumerics + underscore
only, no leading digit, max 100 characters, no leading double underscore.
Variables are typed (length/angle/number) and only compatible types appear
in a field's picker; listed in the History panel; right-click to rename;
changing a value updates every consumer; creation-order rule: a variable can
only reference PREVIOUSLY created variables. Labels show the variable name
when selected and "fx 40" when not. Expressions in any dimension field
reference variables ("Cap Height / 2", "Pattern Length - Circle Diameter +
(Circle Diameter/2)"); results recompute on variable change; expressions can
be copied/pasted between fields. Built-in function library: sqrt, sign,
floor, ceil, round, abs, mod, min, max, avg, sin/cos/tan/cotan/sec/cosec +
their inverses + arctan2, pi(), radians(); evaluation uses the Parasolid
1e-8 tolerance. Unit handling: cross-unit conversion within a type works
(5mm + 2cm → 25mm); mixing unit TYPES (e.g. length + angle) errors;
intermediate area/volume results are allowed but the FINAL result must be a
single dimension. Feet/inch symbol notation is accepted with documented
parser pitfalls: 1/2" mis-parses as 1/(2 in); 1' 1/2" errors. Feature
dimensions (Extrude distance, Fillet radius, Shell thickness,
pattern Total/Spacing/Quantity) all accept variables.
**Status:** ✅ implemented (Phase D). Named variables with expression formulas
(`ExpressionEvaluator`), consumed by feature parameters via `Expr`; editing a
variable rebuilds every dependent feature in one undo step. Covered by
`ExpressionEvaluatorTests`, `VariablesTests`, `VariableFanoutTests`,
`PersistedVariableTests`.
**Missing:** driving SKETCH dimensions from variables (feature parameters only
today).

---

# 7. Navigation & views

### 7.1 Camera navigation (touch/pen)

**Spec:** iPad: one-finger drag on the grid orbits; two-finger pan moves the
camera; pinch zooms; with 2-Finger Rotation enabled a two-finger twist rotates
the view. Pencil never orbits — it draws/selects. Double-tap a face with a
finger = zoom to face; double-tap the Orientation Cube = reset view. Camera
never locks up mid-tool. Desktop mappings + Navigation Presets (the reference app
Default/Classic + Alias/CATIA/NX/Blender/Plasticity/Fusion 360/OnShape/Rhino/
SketchUp/SolidWorks emulations).
**Status:** 🟡 partial — two-finger pan and pinch zoom are implemented and
never blocked; one-finger orbit works from empty grid but IS claimed by
active tools — sketch-mode drags draw, extrude/face-pull drags pull, gizmo
drags transform, and drags starting over a filled profile begin a pull
(`ViewportGestureController.handleOrbit`'s `.began` branch offers the drag
to the `ViewportView.gestureDragBegan` delegate first and falls back to
orbit only when no tool claims it). Mid-sketch orbit: tapping the ACTIVE
sketch tool deselects it (`deselectSketchTool`, `tool: nil`), after which
empty-space drags orbit and "Look at Sketch" restores head-on. That
mirrors the reference app's own
convention, so the level stands (`TurntableCamera.orbit/pan/zoom`);
double-tap empty space fits the scene. The Apple Pencil now draws sketch
strokes (`.pencil` accepted on the one-finger recognizer, with
pencil-touch tracking for arbitration). Missing: 2-finger twist rotation,
zoom-to-face on double-tap (double-tap on a body selects it instead —
deliberate choice), presets, scroll/modifier desktop mappings.
**Feasibility:** [mesh-kernel OK]

### 7.2 Orientation Cube

**Spec:** Live view-orientation cube with X/Y/Z labels; 6 faces + 8 corners +
12 edges are clickable — face click enters the 2D planar view (rotation arrows
appear above the cube to spin the plane in 90° steps), corner/edge click goes
to that orthographic view. Drag the cube to rotate freely; double-click/tap
resets to default view. Right-click menu: Default View, Top View, Zoom to Fit.
**Status:** 🟡 partial — a live axis-tinted cube renders in the top-trailing
corner in its own overlay pass (`OrientationCube` + `OrientationCubeRenderer`
reusing the gizmo pipeline); tapping a face or corner animates the camera to
that view (`hitPose` → `CameraAnimator`); cube taps never reach the model.
Drag-to-orbit on the cube works as a UNIVERSAL orbit control (`ViewportView.
gestureDragBegan` claims any drag starting in `OrientationCube.rect` before any
mode-specific handling, so the camera can be freely orbited in EVERY mode —
sketch/extrude/face-pull/gizmo — even when a tool owns the main viewport). A
tap still snaps to the view; only the drag orbits. **Face names** (Top /
Bottom / Front / Back / Left / Right) are drawn over the cube for the faces
turned toward the camera, fading out as a face rotates away so only the ones
you could sensibly tap are named; the names are `StandardView.rawValue`, so
the cube and the Views menu can never disagree about which way is Front
(`OrientationCube.faceLabels` + `OrientationCubeLabels`). Missing: edge hits,
X/Y/Z axis labels, double-tap reset, the 2D-planar-view rotation arrows,
context menu.
**Feasibility:** [mesh-kernel OK]

### 7.3 Views & Appearance panel

**Spec:** **Views tab:** Default View; standard views Top/Bottom/Front/Back/
Right/Left + Nearest Ortho View; up to 8 Saved Views (hover empty slot to
Save; right-click Update/Delete); Grid Position = XY | YZ | ZX plane;
SpaceMouse Settings entry when a 3Dconnexion device is present (§7.5).
**Appearance tab:** Animate Camera toggle; 2-Finger Rotation; Field-of-view
slider 0° (orthographic) … 90° (perspective); Show Hidden Edges; Show Pinned
Measurements; Shaders = Shaded | Visualized; Surface Analysis = Zebra
(G0/G1/G2, Direction H/V) | Curvature Map (Scale). View shortcuts Cmd+1…7.
Desktop View-menu extras: Rotate View (fixed-angle camera increments),
Collapse All, Show Properties Sidebar, Enter Full Screen, and a "keep
horizon level" navigation toggle (Staircase tutorial).
**View menu additions (2026-10-12):** Nearest Ortho View (⌘8), Rotate View
left/right/up/down by 15° or 45°, Field of View… (a 0–100° slider; 0° is
orthographic), Grid ▸ XY / YZ / ZX plane and Lock Grid Size (freezes the
zoom-stepped spacing, named in the item), Number Format ▸ Foot & Inch
(architectural to 1/16″) and Degree Format (fractional degrees-minutes) —
all also in Command Search (`ViewMenuFormatTests`, `ViewsUITests`).
**Status:** 🟡 partial — a Views toolbar menu offers the six standard views
(Top/Bottom/Front/Back/Right/Left) plus Isometric (`StandardView`,
`applyStandardView`, animated through `CameraAnimator`) and an
**Orthographic** projection toggle (`CameraProjection.orthographic` branch
in `TurntableCamera.projectionMatrix`); the same menu hosts the Display
shader submenu + Show Hidden Edges (§16.4), Ground Shadow (§14), Isolate
(§16.2), and Section (§16.1) entries. Missing: saved views, Nearest Ortho
View, grid-position setting, the FOV slider (toggle only), 2-finger
rotation option, surface analysis, view shortcuts.
**Feasibility:** [mesh-kernel OK]

### 7.4 Grid & units

**Spec:** Grid fills the design space; its resolution changes dynamically with
zoom; the Units (#) button shows current grid resolution and sets unit
(mm/cm/m/in/ft), Lock Grid toggle, inch/degree format (architectural or
decimal feet-inches; decimal or fractional degrees).
**Status:** 🟡 partial — procedural anti-aliased ground grid rendered
(`Renderer` + `Shaders.metal`); implicit fixed units (1 unit = 1 mm at STL
export). Missing: zoom-adaptive resolution display, units UI, unit
conversions, grid lock, grid on other planes.
**Feasibility:** [mesh-kernel OK]

### 7.5 Peripherals: SpaceMouse & Wacom

**Spec:** 3Dconnexion SpaceMouse devices drive 3D navigation, configured via
SpaceMouse Settings under the Views menu; Wacom pen displays/tablets act as
pen input on desktop (pen draws/selects, touch/mouse navigates — same split
as Apple Pencil).
**Status:** 🟡 partial — **SpaceMouse built 2026-10-13** on the Mac and the
web: `Interaction/SpaceMouse.swift` parses the HID reports (six-axis report
1, older split 1 + 2, buttons 3; or IOKit element values) and integrates
them each frame into turntable motion in 3Dconnexion's object mode (push =
pan, pull/push = zoom, tilt = elevation, twist = spin; roll left out so the
view stays upright), with a dead zone and a precision curve. Buttons: Menu =
Isometric, Fit = Fit View, the view keys = the standard views. Settings ▸
SpaceMouse: speed, Rotation / Pan and Zoom, Dominant Axis Only, an Invert
per axis; Views ▸ SpaceMouse Settings… while one is connected. The Mac reads
it through IOKit HID (`App/SpaceMouseHIDMonitor.swift`; USB and Bluetooth
sandbox entitlements), the web through WebHID (Chrome/Edge,
`editor/spacemouse.ts`). iPadOS gives apps no access to the device, so the
iPad has none. Tests: `SpaceMouseTests`, `/v1/spacemouse` (DEBUG),
web `spacemouse-smoke.mjs`. Directions are set from the HID convention, not
yet confirmed on a physical device — each axis can be inverted. Missing:
Wacom (pen input on the desktop).
**Feasibility:** [platform/service] (3Dconnexion/Wacom SDK + OS integration)

---

# 8. Selection & gestures

### 8.1 Core selection

**Spec:** Single tap selects the sub-element under the pointer (face, edge,
sketch element); tapping a body selects the planar face under the finger;
double-tap/double-click selects the whole body/connected group. Selected items
stay visible (highlighted through occluders). Deselect: tap empty space /
Escape / Cmd+. . Shift+click multi-selects (macOS Selection Extension setting
can invert this — built 2026-10-13, Settings ▸ Interface; §17). Selecting a sketch element from 3D jumps straight into
editing that sketch without rotating the camera.
**Status:** 🟡 partial — tap = planar face selection with orange highlight
(`selectFaceOrBody` + `FaceTopology`), fallback to whole body on curved
regions; double-tap = whole body; tap empty = deselect; sketch elements are
tap-selectable while in sketch mode (`selectedSketchEntityIDs`). Missing:
edge selection, multi-select, highlight-through-occluders,
jump-into-sketch-on-tap from 3D.
**Feasibility:** [mesh-kernel OK]

### 8.2 Area (box) selection + filters

**Spec:** Drag a box: left-to-right selects only items COMPLETELY inside
(window); right-to-left selects everything TOUCHED (crossing). While the box is
active, Tab cycles selection filters, or keys B (bodies) / F (faces) /
E (edges); after a drag-select Tab reveals a slider to limit the selection.
Long-tap then drag = area select on touch.
**Status:** 🟡 partial — a palette Select mode: one-finger drags draw the
marquee (camera orbit is suspended), left→right = window (solid rect, fully
inside only), right→left = crossing (dashed rect, touched selects) —
`AreaSelect` implements the membership rules over projected mesh vertices /
tessellated sketch points, skipping hidden items. The status pill carries
Bodies/Sketches filter chips; the resulting multi-selection shows a count +
combined-bounds info bar, palette Delete removes it in one command. Missing:
faces/edges filters (B/F/E), Tab filter cycling, the post-drag limit slider,
and long-tap-drag entry without the mode.
**Feasibility:** [mesh-kernel OK]

### 8.3 Overlapping-item disambiguation & Select Through

**Spec:** When multiple candidates overlap under the cursor, a pop-up lists
them by name (hover highlights orange, parent sketch gets a thicker blue
outline). "Select Through This Point" (context menu or Cmd+Shift+S) lists
everything under the screen point through depth — faces, bodies, sketch
profiles — for occluded selection; Shift + select-through adds to selection.
**Status:** 🟡 partial — long-press in the viewport opens a "Select Through"
popup listing every body under the point sorted by depth
(`HitTester.pickAllBodies`); choosing one by name selects it and dismisses.
Missing: faces/sketch profiles in the list, hover highlighting, additive
Shift + select-through, Cmd+Shift+S.
**Feasibility:** [mesh-kernel OK]

### 8.4 Keyboard shortcuts, hotkeys, Command Search

**Spec:** Sketch hotkeys A/C/G/I/L/O/R/T; modeling E/F/H/M/N/P/S/V/W; boolean
Cmd+U/B/I; constraints Shift+letter; Undo Cmd+Z, Redo Shift+Cmd+Z; Select all
Cmd+A; view Cmd+1…7; three-finger swipe left/right = Undo/Redo on iPad; Single
Key Action setting = Hotkeys | Command Search; customizable shortcuts;
cheat-sheet via Help or long-press Cmd. **Space bar:** hover a face + Space
= zoom to that face; with a sketch selected, Space rotates the camera to the
sketch's perpendicular (head-on orthographic) view. **Dashboard shortcuts:**
New Project; Import into the CURRENT project (Shift+Cmd+I) vs Import as a
NEW project (Opt+Cmd+I) as distinct commands; folder navigation (Cmd+[ /
Cmd+], Up/Down, expand/collapse); Copy/Paste projects (Cmd+C/V); Rename,
Duplicate, Delete. **Command Search:** X or Cmd+F opens a
fuzzy launcher ("p3" → "Add Plane - 3 Points", "snu" → "Scale - Non-uniform");
arrows cycle, Enter runs, recents shown when empty; pre-selection scopes
results.
**Cut / Copy / Paste (2026-10-12):** ⌘X / ⌘C / ⌘V (and Command Search)
copy the selected bodies — or, while sketching, the selected sketch items —
to the app's clipboard (`EditorClipboard`); Paste drops copies in place,
selected, as one undo step, and works across designs. Bodies keep their exact
solid. `ClipboardUITests`.
**Status:** 🟡 partial — `CommandRegistry` is the single catalog both paths
resolve against, which is what makes Single Key Action possible at all: a bare
letter is EITHER a hotkey or the first character of a Command Search query,
and with the setting on Command Search bare letters stop dispatching while
modified chords still fire. The spec's key map is bound: sketch A/C/G/I/L/O/
R/T, modeling E/F/H/M/N/P/S/V/W, booleans ⌘U/B/I, ⌘Z / ⇧⌘Z / ⌘A, views ⌘1–7,
Space, and — as the spec insists — ⇧⌘I (import into the current project) and
⌥⌘I (import as a NEW project) as separate commands. Tests assert no two
commands share a chord, since a duplicate makes one unreachable.
**Command Search** is a fuzzy launcher biased toward word starts, which is
what makes the spec's own examples work: "p3" → "Add Plane - 3 Points" and
"snu" → "Scale - Non-uniform" both rank first. An empty query shows recents
(most-recent-first, de-duplicated, capped), and a category scope implements
"pre-selection scopes results". `cheatSheet` groups the bound commands for the
long-press-⌘ sheet. Covered by `CommandRegistryTests`.
**Missing:** the UIKit key-command wiring and the launcher/cheat-sheet UI,
and the three-finger undo/redo swipe.
**Customizable shortcuts (built 2026-10-13):** Settings ▸ Interface ▸ Keyboard Shortcuts lists
every command a key can run, by category, with search. Tap one and press the new keys (Delete
removes, Escape cancels); a chord another command had moves over and the page names the command
that lost it; Reset to Default / Reset All. The system's chords (⌘Q ⌘W ⌘H ⌘M ⌘, ⌘T ⌘R ⌘L) and
bare digits (they type values) are refused. Stored as the difference from the shipped keys
(`ShortcutCustomization`), so later default changes still arrive; `CommandRegistry.all` is the
customized catalog every path reads — key commands, Command Search, the web. Web: the same sheet;
the page records keys and takes only the ⌘ keys the catalog uses. Tests: `KeyboardShortcutsTests`,
`KeyboardShortcutsUITests`, web `shortcuts-smoke.mjs`.
**Feasibility:** [mesh-kernel OK]

---

# 9. Adaptive UI & tool access

### 9.1 Adaptive (selection-based) menu

**Spec:** Pre-select elements → the adaptive menu recommends valid tools,
updating as the selection grows. Canonical mappings: face → Offset Face;
sketch profile → Extrude; body → Move/Rotate (gizmo appears immediately);
sketch line/curve → Sketch mode; line+face → Rotate Around Axis; profile+axis
→ Revolve; two faces of different bodies → Align / Replace Face. "More"
reveals additional valid tools. Many tools commit without Done: tap an empty
area of the grid.
**Status:** 🟡 partial (borderline — kept only for the wired conventions,
which are the same behaviors already counted under §4.1, §5.1, and §8.1): no
suggestion menu or "More" overflow exists anywhere, and the item's core
deliverable — a menu recommending valid tools — is 0% present. The credited
conventions: selecting a profile fill jumps into Extrude, a selected body
immediately shows the move gizmo, tapping the grid commits a profile extrude
(face pulls invert this — see §4.1). The only genuinely selection-adaptive
UI is the contextual `NumericInputBar`, the mode-dependent status pill
(`EditorView`), and selection-conditional button disabling in
`ToolPaletteView`. Missing: the actual suggestion menu, the More overflow,
every unimplemented tool mapping.
**Feasibility:** [mesh-kernel OK]

### 9.2 Main menu, modes area, context menus

**Spec:** Left main menu: Search, Sketch, Insert, Construct, Transform, Tools
(icons; labels per setting; interface side swappable Left/Right for
left-handed use). Modes cluster (bottom-left): Section View, Isolate, Measure
toggles adapting to selection. Right-click context menus everywhere (Isolate,
Zoom to Selection, Reveal in Items, Select Through, sketch-tool options).
Desktop menu bar File/Edit/View/Help (+ Sketch/Add/Transform/Tools on macOS).
Top bar: back, project name + sync, undo/redo, Share, More (Import/Export/
Settings).
**Status:** 🟡 partial — a floating left palette exists with Sketch
(Line/Rect/Circle/Arc/Ellipse/Polygon/Trim), Combine (booleans), Transform
(Scale/Mirror), and Edit (Measure/Delete) sections (`ToolPaletteView`), plus
a top status pill for mode prompts and a navigation toolbar
(undo/redo/fit/Views/Items/Import/Export). Missing: the real menu taxonomy,
modes cluster, context menus, command search, Share/More menus.
**Feasibility:** [mesh-kernel OK]

---

# 10. Design History & parametrics

### 10.1 History sidebar (feature tree)

**Spec:** Every edit records a step; each step is an expandable card exposing
its parameters (Extrude distance, Fillet radius, boolean Type, target/tool
lists, Subtract-From scope…) editable retroactively — the whole downstream
history rebuilds automatically, live-previewing while dragging (spline drag →
loft updates). Steps can be REORDERED by dragging (order matters — moving a
fillet before a shell changes the wall; bad orders produce per-step errors).
Step menu: Insert Breakpoint (temporarily disables everything after; features
added while active are inserted at that point; removing rebuilds — and the
breakpoint bar is DRAGGABLE up/down the history tree to scrub the rebuild
point: "drag the breakpoint back down to replay"), Suppress/
Unsuppress (removes from evaluation; downstream refs may error), Zoom To,
Rename, Duplicate, Delete. Deleting a BODY is itself a recorded step in the
feature tree (suppressible/deletable like any other). Selecting a body
filters History to related steps;
Isolate filters likewise. History > Merge flattens all steps (options: keep/
delete sketches, keep/delete variables; irreversible after quitting). With the
sidebar closed the app behaves as a pure direct-modeling tool, but steps still
record in the background.

**Recording semantics:** sketch edits are NOT recorded as history steps,
while direct edits ARE appended; editing an existing step's parameters
leaves no new record (in-place parametric edit). Deleting a body from Items
adds a Delete step, whereas deleting the originating STEP from History is
the "correct" cleanup — which can itself trigger reference-loss errors
downstream (Quick concepts pt 3; Design History and importing).

**Error & repair UX:** a failing step shows an error badge (exclamation
mark) with a "Fix" action that highlights the stale references in YELLOW;
messages like "invalid selection — profile missing two references" name the
loss; deleting an originating step raises reference-loss errors in dependent
steps. Documented repair flows: remove the missing face from a Face Offset
selection; re-project a lost face, then re-reference the extrusion profile;
re-select the original face to fix a broken Shell (Action camera pts 2–3;
Floor fan).
**Filter by (2026-10-12):** the History header's filter menu narrows the
list to Variables (features driven by a variable formula), Isolated Items
(features of the isolated bodies) and Related to Selection (features that
produced a selected body); filters combine, and one that can't apply right
now is disabled.
**Status:** ✅ implemented (Phase D). A real parametric feature graph
(`FeatureGraph`/`FeatureNode`) with a History sidebar: editable parameters that
rebuild everything downstream, topological naming so a `FaceRef`/`EdgeRef`
re-resolves against rebuilt geometry, rollback marker, drag-reorder, suppress/
un-suppress, and per-node error badges. Covered by `FeatureGraphEvalTests`,
`HistoryPanelUITests`, `HistoryReorderUITests`.
**Missing:** feature grouping/folders, and renaming a node from the sidebar.

### 10.2 Direct modeling with model-aware dimensions

**Spec:** Faces are directly draggable without naming a tool; faces (or
Shift-selected face chains) can be deleted outright with automatic healing
(§4.16); dimension labels
show model-based totals (full cylinder height, wall thickness) so exact values
can be typed; sketches stay connected to bodies (editing a sketch dimension
updates the derived body); each direct edit records as a history step (users
delete them and edit the source feature instead, to keep history clean).
**Status:** 🟡 partial — direct face push/pull with automatic booleans works
(the flagship v0.2 feature); a numeric distance field exists during the pull.
Missing: model-aware total dimensions, sketch↔body connectivity (bodies are
baked meshes; source sketches don't drive them), history recording as
editable steps.
**Feasibility:** face push/pull [mesh-kernel OK]; connectivity
[needs history engine]

### 10.3 Undo/Redo

**Spec:** Full-length undo/redo queue for all actions; Cmd+Z / Shift+Cmd+Z;
three-finger swipes on iPad; Edit-menu + toolbar buttons.
**Status:** 🟡 partial — command-based undo/redo covers most operations
(add/delete/transform/boolean/extrude/sketch-entity/primitive) with
selection sanitization after history jumps
(`EditorViewModel.undo/redo/sanitizeAfterHistoryChange`). Three gaps against
"full-length … for all actions": (1) `UndoStack` caps history at 50 commands
and silently drops the oldest (`limit = 50`; `removeFirst` on overflow) —
not full-length; (2) creating the sketch container bypasses the command
stack (`EditorViewModel.beginSketch` appends the `Sketch` via the
non-undoable `session.preview` path), so undo can remove sketch entities but
never the sketch itself; (3) sanitization resets only
`.editingPrimitive`/`.selected` when their body is gone —
`.pickingBooleanTool` survives undo with a dead target ID (recoverable only
via Cancel). Gesture/keyboard bindings missing (buttons only) — noted under
§8.4.
**Feasibility:** [mesh-kernel OK]

---

# 11. Items Manager

**Spec:** Sidebar listing every item — Body, Sketch, Construction plane/axis,
Mesh, Image, Folder — with type icons; adjustable width; filter dropdown by
type; row selection feeds the adaptive menu; Ctrl/Cmd+click and Shift+click
multi-select. Per-row: Visibility eye toggle (sketches auto-hide after an
extrude consumes them; folder eye toggles all children), Rename (right-click /
tap-and-hold), Zoom To, Delete. Image rows expose an opacity percentage.
Folders: create from selection (button bottom-left), drag-and-drop to
organize, nested folders. "Reveal in Items" from the modeling space highlights
the item's row. Three-dots menu: Show Hidden Items, Invert All Item
Visibility. Names are shared with History (rename in one place updates both).
**Visibility menu (2026-10-12):** the Items header's eye menu has Show
Hidden Bodies and Invert Body Visibility (each one undo step); Reveal in
Items Sidebar opens Items on the selection; all three in Command Search
(`ItemsUITests`).
**Status:** 🟡 partial — an Items panel (toolbar "Items" button,
`ItemsPanelView`) lists bodies, sketches, construction planes, **images**,
and **symbols** with type icons; per row: visibility eye
(`SetItemVisibilityCommand`), inline rename (`RenameItemCommand`), delete,
tap-to-select, and Zoom To (camera fit to the item's AABB). Parity target:
sketches consumed into a body (extrude/revolve/sweep/loft — profile, loft
sections, sweep spine) auto-hide in the same undo step
(`consumedSketchHideCommands`); the eye un-hides them, and re-opening a
hidden sketch for editing still un-hides it. `isHidden` persists.
**Folders** (`ItemFolder`, `ItemFolderTree`): a nested tree at the top of
the panel holding bodies, sketches, planes, axes and images; "New Folder"
takes the current body selection (create-from-selection); every row's menu
has "Move to Folder" (submenu of the whole tree + "New Folder with Item");
rows drag onto folder rows, or onto a section header to file them back out;
the folder eye hides/shows everything inside as one undo step; inline
rename; "New Subfolder"; "Remove Folder" (contents move up a level) vs
"Delete Folder and Items" (one undo step). Every edit is a
`SetItemFoldersCommand` (before/after of the small tree). Persisted as one
JSON column (`Project.itemFoldersData`), carried by `.os3d` archives and
remapped on duplicate. Missing: filter dropdown,
multi-select, per-row image opacity percentage (opacity edits live in the
image bar), Reveal in Items, Show Hidden Items / Invert Visibility menu,
shared names with History (no history engine).
**Feasibility:** [mesh-kernel OK]

---

# 12. Import / Export

### 12.1 Import

**Spec:** Formats — 2D: DWG, DXF (lines, polylines, beziers, arcs, circles/
ellipses, polygons; annotations/layers/colors dropped). 3D: X_T/X_B
(Parasolid), STEP, IGES, STL (reference only), its own native format,
SLDPRT, SLDASM
(+ Enterprise: NX, CATIA, Creo, Solid Edge, JT). Images: PNG/JPG/PDF(1 page)/
TIFF/BMP/ICO/RAW/GIF. Limits: 1 km³ design space. Import Preferences (STEP/
IGES/CATIA/SolidWorks/Solid Edge): Simplify Geometry, Advanced Healing
(Parasolid Bodyshop), Healing (HOOPS), Accurate Edge Computation, Sewing,
Import Planar Curves as Sketches. Native-format imports keep editable per-feature
history; all other formats arrive as a single Import history step. STEP
assembly hierarchy → nested folders. Mesh rules: booleans work only on closed
mesh bodies; any boolean involving a mesh yields a mesh.
**IGES (2026-10-12):** Import ▸ IGES File… reads solids (and sews IGES surface
models into solids where they close), healed and validated like STEP.
**FreeCAD (2026-10-16):** Import ▸ FreeCAD File… reads an .FCStd
(`FreeCADKit`): every VISIBLE object with a stored shape becomes a body —
exact, since FreeCAD's PartShape.brp files are the same OpenCASCADE BRep
text our kernel reads — named by its label, coloured from ShapeAppearance
(FreeCAD 1.x, the binary material list) or ShapeColor + Transparency
(older), placed by the containers around it (App::Part, assemblies);
App::Links show their target in the link's placement (LinkTransform
honoured; link arrays and links to other files are left out); a PartDesign
Body stands for its features; hidden inputs (a Cut's box and cylinder) and
a hidden container's contents stay out. Shapes go through the hardened
reader (`shapeFromSerialized`: plausible section counts, deadline, heal and
validate). Sketches and other shapes with no surface, and binary-BRep
shapes, are counted in an "Imported 9 of 10 objects" notice. One undo
step; the camera frames what arrived. Checked against FreeCAD's own
examples (EngineBlock 10 bodies, AssemblyExample 13 linked parts placed,
PartDesignExample, draft_test_objects; `FreeCADKitTests` with
OS3D_FCSTD_SAMPLES, `scripts/freecad-smoke.mjs` with FCSTD_SAMPLES). A
part too big to mesh at render quality inside the mesher's deadline (the
EngineBlock's block in the browser) now arrives at a coarser tessellation
instead of being dropped — STEP and IGES too. Also fixed: zip entries
that are empty files (FreeCAD writes them) no longer fail the whole zip.
**Status:** 🟡 partial. **STEP import now ships** (`OCCTKernel.readSTEP`,
OCCT DataExchange) — each solid in the file becomes a body carrying its
analytic B-rep, so imported geometry is exact rather than tessellated. Also
toolbar Import menu: **OBJ** (`OBJImporter` — the read half of `OBJExporter`,
so an export/edit-elsewhere/re-import round trip returns the same volume and
bounds; `o`/`g` groups import as separate bodies, polygon faces fan-
triangulate, and `v/vt/vn`, `v//vn`, and negative indices all parse, with
normals recomputed from winding rather than trusted), STL (binary or ASCII, parsed
and welded into a solid mesh body — `STLImporter` → `EuclidBridge` weld path
→ `AddBodyCommand`; imported bodies boolean like any native body since
everything is a mesh here), DXF (R12/R2000-common subset — LINE, CIRCLE,
ARC, LW/POLYLINE — landing in a ground-plane sketch as one undo step,
`DXFKit.importDXF`), and reference images (PNG/JPEG via Photos or
Files, §6.3), and textured meshes — glTF/GLB, USDZ, OBJ+MTL, .blend, or a
zip of them (`MeshImportKit`). **Import Units prompt** (Shapr3D parity):
every mesh pick (STL included) opens `MeshUnitPromptSheet` showing the
model's size under mm / cm / m / in / ft with the detected unit
preselected — declared for glTF/USD/Blender, a size guess for OBJ/STL —
and builds only on Import. Missing: every other format, import
preferences, assembly folders.
**Feasibility:** STL/OBJ/3MF/DXF [mesh-kernel OK]; STEP/IGES
[needs B-rep kernel] (OpenCASCADE); X_T/X_B, SLDPRT/SLDASM, CATIA/NX/Creo/
Solid Edge/JT — commercial-licensed formats, see IMPLEMENTATION_PLAN;
images [mesh-kernel OK]

### 12.2 Export

**Spec:** Formats — 3D: its native format, X_T/X_B, STEP (AP203/AP214/AP242, ASCII/
binary), IGES, 3MF, STL, OBJ (with colors), GLB, USDZ; 2D: DWG, DXF, SVG,
PDF, JPEG, PNG; Slicer (by Prusa) hand-off (EasyPrint browser / PrusaSlicer
desktop; Resolution Low/High/Custom, Include Mesh Bodies default ON, Include
Hidden Items default OFF, file name). Export options: file name, format
sub-options, Include Dimensions / Hidden Items / Mesh Bodies / Hidden
Sketches / Vertex Colors, Compress Geometries/Textures, Resolution with custom
deviation + angle tolerances, Save Each First-Level Item Separately (ZIP),
Save Each Sketch Plane Separately (ZIP), Units (mm/cm/m/in/ft — STL is
unitless so the unit is declared at export). Favorite formats (star) persist;
batch export multiple formats; isolated parts exportable in any type except
the native one. Screenshot tool: grid on/off, transparency, body edges, item chooser,
resolution Actual/Double/FullHD/4K/8K, remembers settings, clipboard shortcut.
**IGES (2026-10-12):** Export ▸ IGES writes the exact B-rep (IGES 5.3, solids
as MSBO, mm) — same analytic-bodies-only rule as STEP (`STEPKitTests`).
**FreeCAD (2026-10-16):** Export ▸ FreeCAD (.FCStd) writes a document
FreeCAD opens: one Part::Feature per analytic body (placement baked into
its BRep, format version 2 so every FreeCAD since 0.17 reads it), labelled
with the body's name, its colour as both ShapeAppearance (1.x) and
ShapeColor (older) — declared as written by 0.21, so FreeCAD 1.1+ reads
the colour bytes the old way — and hidden bodies hidden. Zip entries in
the order FreeCAD's reader asks for them (Document.xml, the shapes,
GuiDocument.xml, the colours). Mesh-only bodies are skipped by name, as
for STEP. Not yet opened in FreeCAD itself (not installed on the build
machine): checked against FreeCAD's restore code and by reading back.
**SVG from Sketch (2026-10-12):** the open (or ground-plane) sketch as an SVG
drawing in millimetres, Y flipped to read head-on; lines, circles, arcs and
ellipses exact, splines tessellated (`SVGKitTests`).
**Export to Slicer (2026-10-12):** the visible bodies as a print-ready 3MF
(`SlicerExport`): turned Z-up, lowest point on the bed, centred in x/y, the
arrangement kept, named after the design. The Mac opens it in the app that
handles .3mf (the installed slicer), falling back to a save panel; the iPad
hands it to the share sheet, where slicer apps take it; the web downloads it
(`SlicerExportTests`). No per-slicer picker or resolution options.
**Status:** 🟡 partial. **STEP (AP214) export now ships** via OCCT
DataExchange (`OCCTKernel.writeSTEP`) — unlike every mesh format below it
carries the EXACT B-rep, so analytic surfaces survive into other CAD
(`OCCTKernelTests.testSTEPRoundTripPreservesAnalyticTopology` round-trips a
filleted cylinder with its cylindrical/torus/planar faces intact). Mesh
formats, toolbar Export menu (1 unit = 1 mm): STL (binary,
`STLExporter`), OBJ (`OBJExporter`), 3MF (`ThreeMFExporter`, zip + XML),
**GLB** (`GLBExporter`, glTF 2.0 binary, one node/mesh per body), **USDZ**
via ModelIO where the platform can write it (`USDZExporter`; the menu entry
is hidden elsewhere, never faked), and **DXF** of the active/ground sketch
(`DXFKit`, R12 ASCII). OBJ and GLB open an options sheet with a "Separate
File per Body" split (per-item files). Plus a **PNG screenshot** entry with
an options sheet: resolution multiplier, transparent background, and grid
on/off (offscreen renderer capture). Missing: native/X_T/STEP/IGES, DWG/SVG/
PDF, unit options, hidden-item filtering, vertex colors, favorites/batch.
**Feasibility:** OBJ/3MF/GLB/USDZ/PNG [mesh-kernel OK]; STEP/IGES
[needs B-rep kernel]; X_T/X_B commercial; DWG via licensed libs (DXF/SVG
[mesh-kernel OK])

---

# 13. Projects, Sync & Collaboration

### 13.1 Dashboard & project management

**Spec:** Dashboard = default screen: team switcher (subscription type,
settings, logout), Invite Members, live project search, Recents (+ What's
New), Shared with Me, Published Versions page (copy/open/unpublish links),
Drafts (personal, device-sync only), Spaces (team-shared areas with folders),
Learn hub. Project tiles: thumbnail, title, last-edited-by, storage-state
icon. Context menu: Open, Rename, Duplicate, Manage storage, Show Versions,
Export, Delete (cloud-wide, unrecoverable), Quick Export to Favorite Formats
(batch), Save a native-format copy. Folders with drag-and-drop, breadcrumbs, sort by
name/date. One-person-at-a-time editing guidance.
**Status:** 🟡 partial — a project gallery exists: grid of cards with rendered
thumbnails, create, open, rename (alert), duplicate (with bodies/sketches/
thumbnail), delete (`ProjectGalleryView`, SwiftData persistence, debounced
autosave in `DocumentSession`). **Folders** (Shapr3D 5.492): nested
`ProjectFolder`s with a folder sidebar on regular widths, breadcrumbs,
browser-style Back/Forward (⌘[ / ⌘]), folder cards showing their counts,
drag-and-drop of designs and folders onto folder cards / sidebar rows /
crumbs, "Move to Folder…" (context menu, and in Select mode for many at
once), rename, "New Folder Inside", and delete with a confirmation that
spells out what goes with it (the subtree, designs included). New designs,
imports and duplicates land in the folder on screen. Membership is a scalar
`Project.folderID` so old stores migrate lightly (everything at the root).
Missing: search, sort, recents, teams/spaces/drafts, storage states,
everything cloud.
**Feasibility:** local features [mesh-kernel OK]; teams/spaces
[platform/service]

### 13.2 Cloud sync / backup

**Spec:** Projects sync to the account across devices; per-project storage
states Local only | Synced | Cloud only; Download Now / Remove Download;
offline-first everywhere; deletion propagates to all devices.
Platform/account constraints: account SIGNUP is required before use; a
3-DEVICE limit auto-logs-out the device with the oldest login; explicit
online-required actions — download, update, Sync, in-app web links,
import/export to external cloud services — versus modeling, which works
fully offline.
**Status:** ❌ not implemented (local SwiftData only).
**Feasibility:** [platform/service] (CloudKit fallback)

### 13.3 Project Versions

**Spec:** Auto-tracked versions per project; browse with metadata (version #,
"Copy of", edited-by, created, synced, client); "Restore as Latest".
**Status:** 🟡 partial — **local versions built 2026-10-15** (iPad, Mac and
web). The editor keeps the design as a version when it opens with none, then
— after edits — when you leave it, when the app goes to the background and
at most every ten minutes while you work; one identical to the latest
(thumbnail aside) is skipped, and the newest 50 are kept. Gallery ▸ a
design's menu ▸ **Versions…** lists them newest first (thumbnail, number,
date, body count, why: "Before restoring version 3" / "Restored from
version 3"); **Restore as Latest** makes one the design again (same name,
folder and versions; the current state is kept as a version first) and
**Open as Copy** adds it beside the design as "Name (Version 3)". iPad/Mac:
files under Application Support/ProjectVersions (`ProjectVersionStore`,
keyed by `Project.versionsKey`), deleted with the design; restored bodies
keep their analytic solids (the app's own files). Web: an IndexedDB
`versions` store. **Named versions (2026-10-15):** Export ▸ **Save
Version…** keeps the design as it is now under a name (a design unchanged
since its latest version names that one instead), with a "Saved as …"
notice; Versions… shows a named version by its name over "Version 3" and
offers **Name…** / **Rename…** (blank takes the name off). Names are
trimmed to 80 characters; named versions are milestones — the 50-version
limit counts and drops only unnamed ones. Missing: edited-by / client
metadata and syncing (no accounts). Also fixed with it: the .os3d archive now carries construction
axes (`ProjectArchive.axes`) — export, Duplicate, Open on the Web and every
web save used to drop them.
**Feasibility:** [platform/service] (local snapshots feasible without cloud)

### 13.4 Sharing & Published Versions

**Spec:** Share dialog: move to Space, copy link, invite emails as
commenter/viewer. Published Versions: browser-viewable 3D/2D snapshot links
(no install), audience control (anyone/invited/team; Viewer|Commenter),
optional PASSWORD protection on shared Webviewer links (Quad Bike; Rhino
workflow), Include Visualization Materials / 2D Drawings toggles, anchored
comments, PDF download for drawings, Publish Changes / Unpublish, requires
Sync.
**Status:** ❌ not implemented.
**Feasibility:** [platform/service]

### 13.5 Augmented Reality & Vision Pro

**Spec:** iPad in-app AR (Visualization AR button or USDZ export "Preview in
Augmented Reality"): camera placement, move/scale gestures, Object tab,
shutter capture to gallery. Published-Version links open in AR on phones (QR
hand-off from desktop). Third-party via USDZ (Quick Look) or 3MF (no
materials). Vision Pro immersive review is Enterprise-only.
**Status:** 🟡 partial — "AR Preview" in the Export menu writes a temp USDZ
and presents it in QuickLook's AR viewer (`ARQuickLookView`), on platforms
where ModelIO can write USDZ (entry hidden elsewhere). Missing: in-app AR
placement/capture UI, shared-link AR, Vision Pro.
**Feasibility:** USDZ + QuickLook AR [mesh-kernel OK] (ModelIO/RealityKit);
shared-link AR [platform/service]

**Note — subscription plan gating (deliberate scope cut):** the reference app gates
behavior by plan: Basic is limited to 2 projects and export to
low-resolution STL/3MF only; Pro unlocks custom mesh export tolerance;
advanced import formats (NX/CATIA/Creo/Solid Edge/JT) and Vision Pro review
are Enterprise-only. openshape3d implements NO plan gating — every
implemented feature is unconditionally available — so gated limits are
recorded here only to explain corpus workflows, not as product logic to
clone. (Stated explicitly so the omission reads as a decision, not an
oversight.)

---

# 14. Visualization

**Spec:** A separate space (Project Sidebar > Visualization, Tools >
Visualize, or adaptive menu) with real-time rendering. **Materials:** 100+
library entries, category dropdown + instant search, drag-and-drop onto body
or apply to face/body selection, Used Materials list, reset-to-default
(right-click / swipe-left), properties per material: Transmission, IOR, Scale,
Roughness, Auto Match to Body (orientation-aware mapping) vs XYZ-fixed,
Rotate X/Y/Z, color (hex input, Pick Face Color eyedropper, swatches,
Default Body Color), Opacity (modeling-space transparency instead via Utility
materials). Emission materials produce a light-bloom GLOW (Floor fan button
icons). Materials apply per body or per FACE; a body carrying face-level
overrides shows a "multiple materials selected" indicator. **Decals:** import images, drag to place; Scale/Rotate/Opacity/
Wrap adjacent faces/Cylindrical projection. **Custom materials:** import .GLB
(materials only, geometry ignored; per-project, synced, not cross-project).
**Environment:** library + Light Rotation, Sun Elevation, Light Intensity,
Ground Plane (Snap to Model | XY Plane), background color incl. a
TRANSPARENT-background option. **Camera:** focus
point (right-click Set as Focus Point / tap; tap outside removes), Field of
View, Aperture, Blur Intensity (depth of field). **Sharing:** Capture tool
(clean high-res image, no grid/UI), textured USDZ export, AR button,
Generative Render (AI enhancement of a capture; prompt → Generate → Save;
plan-gated, daily limit, requires Sync).
**Status:** 🟡 partial (Visualization workspace v1, 2026-10-13) — Tools ▸
**Visualize** (toolbar palette button, Command Search "Visualize", agent
`view.visualize`) turns the editor into a space of its own: the grid,
edges, tool palette, bottom bars and move gizmo step aside, a tap selects
whole bodies (Shift/⌘ adds), and the **Visualization panel** takes the
Items panel's place. **Materials:** a 48-entry library in ten categories
(Metal, Plastic, Rubber, Wood, Glass, Stone, Ceramic, Fabric, Paint,
Emissive) with instant search and a category filter, a **Used Materials**
row (most used first), tap-to-apply over the selection (one undo step),
Edit… (the Material sheet, now with Opacity and **Glow**) and Reset to
Default. Glass is see-through (drawn in the blended pass). **Glow**
(`BodyMaterialSpec.emission`, optional in the record) shows the surface's
own colour, brightened, whatever the light — no bloom. **Environment**
(`VisualizationEnvironment`, saved with the design: `Project.visualizationData`
and the `.os3d` archive): six presets (Studio, Daylight, Sunset, Overcast,
Warm Interior, Night) with their sky/ground light, sun colour and
background, plus Light Rotation, Sun Elevation and Light Intensity
(sliders preview live, save as one undo step on release), background
Environment / Color / Transparent, and Ground Shadow. While visualizing the
renderer swaps the camera headlight for the world-fixed sun
(`VisualizationLighting`, one pure function shared by iPad, Mac and web),
with a firmer terminator and a sky/ground reflection on polished and metal
surfaces. **Capture** opens the Screenshot sheet with the grid off and a
transparent background when the environment asks for one. The web app
mirrors all of it (panel, lighting in the WebGL shaders).
**Per-face materials (2026-10-15):** the Materials tab's **Apply To:
Bodies | Faces**. Picking faces, a tap takes the face under it (Shift/⌘
adds or removes; empty space clears) — a flat face alone, or a curve's
connected facets short of the flat faces (within one smooth region a flat
face is told from a curve's facets by size, so a filleted plate's top,
fillets and sides are separate), shown with a light tint and an outline —
and a material, Edit… or Reset then dresses just those faces (one undo
step; a whole-body material clears them, undoably). Stored per body
(`Body.faceMaterials`: a point on the face and its normal, body-local, plus
the material; `PersistedBody.faceMaterialsData`, the archive's
`faceMaterials`), found again on the current mesh (`FaceMaterialKit`), so
they follow the body and survive edits that leave the face in place; a
face an edit moves away drops its material. Drawn as patches
(`ViewportScene.facePatches`; Metal and WebGL) in place of those faces:
the body's drawable leaves their triangles out (`BodyDrawable.drawnIndices`,
GPU-cached under a revision of its own; picking and section caps still use
the whole mesh), opaque patches draw with the opaque bodies and
see-through ones (glass, acrylic) in the blended pass, so a glass face
shows the part's inside (2026-10-15). Missing: real PBR/IBL and HDR
environments, transmission/IOR,
image textures for library materials, auto-match mapping, custom
.GLB materials, emission bloom, textured
USDZ / AR, Generative Render.
**Texture mapping (2026-10-15):** a material can carry a pattern — Wood
Grain, Brushed, Carbon Fibre, Knurl, Speckle, Marble — with its **Size**
(one repeat, mm on the part) and **Rotation**, set in the Material sheet's
Texture Mapping section (a new pattern starts at its own size). Patterns
are computed in the shader from the body's own coordinates
(`patternAlbedo` in Shaders.metal and renderer.ts, kept in step), so they
are fixed to the part as it moves and need no image or UVs: wood grain
rings round the part's vertical axis with fibres along it, the flat
patterns are laid on the plane each surface mostly faces. Library: Oak,
Walnut, Maple, Plywood (wood grain), Brushed Aluminum, Knurled Steel,
Carbon Fibre, Concrete and Granite (speckle), Marble. Saved with the
material only when set (`BodyMaterialSpec.pattern`, `patternSize`,
`patternRotation`).
**Image textures (2026-10-16):** Texture Mapping ▸ **Image** lays a picture
of your own (Photos or Files on the iPad, the file picker on the web; kept
at most 1024 px a side, JPEG — PNG with transparency) on any body, from its
three sides — blended by how much the surface faces each, so curves and
fillets carry no hard seam — fixed to the part, each side reading the right
way round from outside. Size is the picture's width on the part (50 mm to
start; the height follows the picture), Rotation turns it; it repeats
beyond. The colour tints it (a first picture sets it to white). Works on
faces too (face materials). Apply waits for a picture. Stored as the
material's `baseColorTexture` with pattern `image` (shader value 7, after
the procedural ones, so their numbers are unchanged); textures are keyed by
the picture's fingerprint (`ImageFingerprint`), so a new picture reloads.
Also fixed: the Material sheet's Apply used to drop an imported mesh's own
texture; it is kept now.
**Decals (2026-10-15):** Visualize ▸ **Decals**: Add Decal (Photos or
Files on the iPad, the file picker on the web; images kept at most 2048 px a
side, PNG), then a tap on a body puts it there — centred on the tap, facing
out of the surface, a tidy third of the body's size. Each decal is listed
with Move on the Surface (the next tap moves it), Remove, and — selected —
Size, Rotation and Opacity sliders (live while dragging, one undo step on
release). A decal is projected along the surface normal where it was placed
(`DecalKit.frame`: upright on a wall, away from the viewer on a top face),
so it lies flat on a flat face and wraps a curved one, fading where the
surface turns away; it is drawn by drawing its body again — its own
triangles and its face-material patches — through `fragment_decal` /
`DECAL_FS`, which keeps what falls in its box. Decals are the document's
(`DesignDocument.decals`, `Project.decalsData`, the archive's `decals`),
each naming its body, so they survive rebuilds; merges and Paste copy them
with their bodies. Missing: dragging a decal by hand, tiling.
**Depth of field (2026-10-15):** Environment ▸ Camera ▸ **Depth of Field**,
with **Blur** (0–100 %) and **Pick Focus Point** (the next tap on the model
sets where the camera focuses; **Focus on View Centre** goes back to the
orbit target). Saved with the environment (`depthOfField`, `blur`,
`focusPoint`). The scene is drawn into textures of its own with its depth,
then blurred onto the screen before the overlays — and into captures —
each pixel by its distance from the focus distance
(`DepthOfFieldKit.radius`: none at the focus, the widest, 2 % of the image
height × Blur, a third of the focus distance off it), a 48-tap disc that
counts a tap only where its own blur or the centre's reaches it (Metal
`fragment_depthOfField`, WebGL `DOF_FS`). Off in wireframe. Behind glass the
blur follows what is behind it.
**Feasibility:** PBR space, materials, decals, environments, DoF, capture
[mesh-kernel OK] (pure Metal renderer work); the material *library content*
itself is an asset-sourcing problem; Generative Render [platform/service]

---

# 15. Drawings (2D)

**Spec:** Project Sidebar > Drawings > Create Drawing → select body → Drawing
Preferences (title, sheet size portrait/landscape, ISO/ANSI, view-to-sheet
scale, "Include 4 Views" = front base + left/top/isometric projections) →
sheet generated. Multi-body/subassembly drawings: select MULTIPLE bodies to
draw them together. Alternate entry points: File > New Drawing; double-click
a part in the sidebar > Create Drawing. Views: Base (7 orientations + custom projection angle,
choose bodies), Projection (auto-aligned to base; move together), Section
(place a section line on reference points; drag the arrow to place the view),
Detail (draw a circle around an area → magnified view; own scale/hidden-line
settings). Title block layouts: Simple, Empty Sheet, Border Only, Horizontal,
Vertical, Block, Block with Table; fields auto-fill and are editable.
Dimensions: adaptive auto-dimension on select; Line Length, Point-to-Point,
Point-to-Line, Line-to-Line, Arc Angle, 3-Point Angle, Line-to-Line Angle,
Radius, Diameter, Min-Max Distance; Point-to-Point dimensions carry an
ORIENTATION badge (horizontal | vertical | absolute) with re-placement;
snap-equal placement increments; editor
badge for Prefix/Suffix text and Tolerances (Symmetrical, Deviation, Limits,
Basic); precision via Properties. Geometries: Centerlines (2-Point, 2-Line,
3-Point Circular, 3-Point) — centerlines can SPAN multiple aligned views —
Center Mark, Intersection Mark. Notes (leader or
free, 1200 chars), images. Per-sheet properties: projection angle first/third,
units/precision/decimal separator, line widths per class. Hidden-line toggle
per view; Cmd+R updates the drawing from the model.
**Status:** 🟡 partial (v2, 2026-10-13) — drawings are saved in the design
(`SavedDrawing`, `DesignDocument.drawings`, the `Project.drawingsData` JSON
column and the `.os3d` archive, UUIDs remapped on import). Export ▸
Drawing… reopens the last drawing (or makes one); File ▸ New Drawing
(Command Search) always makes a new one of the selected bodies (every
visible body when none is selected). The sheet's title menu switches
drawings, adds and deletes them; its edits are one undo step ("Edit
Drawing") when the sheet closes. Each drawing has: Front as the base view,
Top and Right placed by the standard (ANSI third angle: Top above, Right to
the right; ISO first angle: Top below, Right to the left), an optional
isometric, hidden lines dashed (`DrawingProjection`: feature edges plus
silhouettes, sampled and tested against the tessellation; seams a mesh
boolean leaves across flat faces and duplicate pieces are dropped), overall
width/height/depth dimensions in the display unit, a border and a title
block (title, scale, sheet, projection, date). **Bodies:** all visible, or
a chosen list. **Section views** (`DrawingViewKit`): a cutting line on
Front, Top or Right, vertical or horizontal, at any position, either way of
looking; the bodies are clipped by the plane, the cut faces closed with
`SectionCapKit` caps and hatched at 45°, and the view drawn like the
standard view that looks the same way (upright, unmirrored), titled
"SECTION A-A". The base view shows the cutting plane as a chain line with
thick ends, arrows in the direction of sight and the letter at each end.
**Detail views:** a circle on Front, Top, Right or the isometric (centre
and size), magnified 2×/4×/5×/10× the sheet scale, titled "DETAIL B (4:1)",
with the circle and letter on the base view. Section and detail views stack
in a column to the right; the automatic scale makes room for them. Letters
skip I, O and Q. **Moving views:** drag a view on the preview; Top and the
side view follow Front and move on their own only along their shared axis;
"Reset View Positions". Options: title, sheet size (A4, A3, Letter,
Tabloid; landscape), standard, scale (automatic = largest standard scale
that fits, or fixed), isometric / hidden lines / dimensions. Exports PDF,
SVG and DXF (layers VISIBLE, HIDDEN with a HIDDEN linetype, CUTTING with a
CENTER linetype, HATCH, DIMENSIONS, BORDER, TEXT) written by the app itself
(`DrawingExport`), so iPad, Mac and web files match. Drawings are
regenerated from the model whenever shown; projections are cached between
option changes and drags. **Dimensions & notes (2026-10-13):** tools over
the preview — Move, Dimension, Note (`DrawingAnnotations.swift`). Dimension
takes two taps on one view, snapping to the ends of its long lines (true
corners, where a straight edge meets a curve) before the samples of curves;
it measures the model in that view's plane (horizontal, vertical or
aligned — chosen from the points, changeable), starts outside the view
clear of its name, and its line drags out from the part. The isometric is
not dimensioned (foreshortened). Note places text, with a leader when tapped
on a line, or free on the sheet; its text is edited in the form. Both keep
their points in the view's own coordinates, so they move and rescale with
it, are saved with the drawing, listed under "Dimensions & Notes", and
exported to PDF / SVG / DXF. **Circles:** each view's lines are joined into
chains and circles fitted to them (`DrawingCircleKit`: every vertex on the
fit, turning one way, pieces of one circle merged); a Dimension tap on an
outline away from a corner gives its diameter ("Ø6 mm", across the circle)
or an arc's radius ("R3 mm"), its leader up and away from the view's
middle, out past the view, and it swings round when dragged. **Centre
marks** (sheet option, on by default): chain-line crosses 2 mm past every
full circle outside the isometric. **Edges and angles:** a view's straight
lines (collinear pieces joined — a circle seen edge-on is one edge, with
nothing to snap to along it) can be tapped with Dimension: two edges give
the angle between them ("63.4°", an arc round where their lines meet, on
the tapped sides, edges carried out or in to it; across the corner, edges
carried through, when the corner is too small to hold it — dragging the
value through the corner flips it), two parallel edges the gap between
them, an edge and a corner the distance square across. A corner wins near
it unless the tap is right on a short edge, along from its ends.
**Tolerances (2026-10-14):** every dimension has Prefix and Suffix text
("2× Ø6 mm THRU") and a Tolerance — None, Symmetrical ("40 ±0.1 mm"),
Deviation (+upper / −lower stacked small after the value), Limits (the two
limits stacked in place of the value) or Basic (the value boxed); the
deviations are typed in the display unit (an angle's in degrees) and kept
when the style changes. The list shows the value on one line ("40
+0.1/-0.05 mm"). PDF text now keeps Ø, °, ± and × (WinAnsi codes; they
were written as "?"). **Centrelines (2026-10-15):** a Centreline tool:
two parallel edges — visible, or the hidden sides of a hole seen side-on —
give the axis midway between them along both; two points or circles (a
circle's outline stands for its centre) the line through them. Drawn as a
chain line 3 mm past its ends, listed as "Centreline", follows its view,
not draggable (a drag on it moves the view). Tests:
`DrawingAnnotationsTests`, `DrawingUITests`, web
`drawing-annotations-smoke.mjs`. **Precision (2026-10-15):** each
dimension has a Precision picker — Auto (as the canvas writes it), 1, 0.1
… 0.0001 — fixing its decimals with trailing zeros kept ("40.00 mm",
"1.500\"", "26.565°"); the tolerance follows it ("±0.10"), a zero
deviation stays "0". Saved per dimension, clamped 0–4 on load.
**Bolt circles (2026-10-15):** a Bolt Circle tool: three holes (a
circle's outline stands for its centre) or points of one view give the
chain circle through them, listed as "Bolt Circle", selected at its top,
not draggable; three points in a line start again. Dashed lines drawn as
connected runs (`DrawingExport.runs`) — SVG / PDF subpaths, DXF
POLYLINEs with continuous linetype (flag 128) — so a dash pattern flows
round a curve instead of restarting on each short side.
**Title blocks (2026-10-15):** a Title Block layout per drawing — Simple
(title over scale, sheet, projection, date; 120 × 28 mm), Detailed (adds
company, part number, revision, material, drawn by, checked by — typed
in the sheet's form; 180 × 36 mm) or None (border only, the views take
the space). Values too long for their cell shrink to 60 %, then end in
"..."; fields are kept while another layout is shown. The views' area
now also keeps 3 mm under the border for the top views' names.
**Multiple sheets (2026-10-15):** a drawing has one or more sheets — tabs
under the preview, + adds a sheet after the one shown (same paper, scale,
view choices and bodies, nothing placed on it yet), Delete Sheet removes
the one shown (never the last). Each sheet has its own paper size, scale,
view toggles, bodies, section / detail views, moved views and dimensions;
the title, standard and title block are the drawing's. The title block's
SHEET cell reads "A3, 2 of 3" once there are several; view letters stay
unique across sheets. PDF export writes a page per sheet (each its own
size); SVG and DXF write the sheet shown. The first sheet stays in the
drawing's own fields, so older drawings open as one-sheet drawings.
**Custom title blocks (2026-10-15):** a logo — picked from Photos or
Files, laid on white and kept as a JPEG of at most 800 px a side — sits
left of the title (Simple, up to 36 mm wide) or in the company cell
(Detailed, beside the company name, which then loses its label); own
fields (label + value, Add Field / remove) add 11 mm rows of up to four
above the layout. Both are the drawing's, on every sheet. PDF embeds the
JPEG as it is (DCTDecode image XObject); SVG as a data URL; DXF leaves the
logo out. Save as Default keeps the title block (layout, company / drawn
/ checked / material fields, own fields, logo — not part number or
revision) in Settings; a design's first drawing starts with it (later
ones copy the design's last drawing), and Use Default puts it back on the
drawing shown. The web keeps the default in localStorage.
**Centrelines through aligned views (2026-10-15):** a centreline that
runs up (within 0.5°) on Front or Top, or across on Front or the side
view, offers Through Aligned Views when the lined-up view lies across
it; on, it is drawn as one chain line from its own end on through that
view to its far edge (+ the 3 mm overrun) — the hole's axis in Front
carried down through the hole in Top. Its handle stays on its own view.
Missing: free placement of new views from any angle (custom projection
angles, extra projected views), cutting lines through picked points /
stepped sections, spanning section / detail views, the other title-block
layouts (Horizontal, Vertical, Block with Table), DWG.
**Feasibility:** [mesh-kernel OK] for a first version (orthographic
projection + silhouette/hidden-line from meshes; associativity with the model
[needs history engine]; production-grade HLR quality benefits from a B-rep
kernel)

---

# 16. Modes (Section View, Isolate, Measure) & Display

### 16.1 Section View

**Spec:** Cuts the model along a selected plane/planar face (select plane then
toggle, or toggle then select). Gizmo on the plane: drag arrows deeper/
shallower, rotate handles to tilt, Flip badge switches the visible side.
Options: 2D Section View (cross-section + background edges, orthographic;
"Normal to Section" button realigns), Section Only (hide the rest).
Cross-sections render with fill patterns and per-body colors — the
randomized section fill colors apply only to bodies still using the DEFAULT
body color (custom-colored bodies keep their own color). While sectioned:
sketch on the datum plane, measure internal features, select/edit inside —
with the documented caveat that moving/adjusting the section plane prevents
further sketching on the updated cut. Interference highlighting:
overlapping/interpenetrating bodies render RED while sectioned, and
scrubbing the plane across the model serves as a collision-verification
pass — the red disappears once clearance is achieved (Interference
analysis; Wall Clock pt 2). Saved Views can store a section.
**Status:** 🟡 partial — Views → Section (also Command Search "Section
View") arms a plane pick (world + construction plane tiles, or a planar
face); the chosen plane clips the lit, edge, fill, and sketch-line shaders
(`SectionPlaneState` → per-fragment discard), with a drag arrow to move the
plane along its normal. **Caps:** each body's mesh is sliced by the plane
(`SectionCapKit`: crossing segments chained into loops, nested into regions
with holes, triangulated) and the cut drawn solid with a dark outline — a
distinct hue per body while it has the default color, its own color when
custom-colored. **Interference:** bodies whose cuts overlap (positive area —
touching bodies don't count) both turn red, so dragging the plane through an
assembly checks clearance. Badges and Views-menu entries: Flip, **2D**
(2D Section View: orthographic, camera head-on to the cut from the removed
side; again returns to the previous projection), **Section Only** (hides
the bodies, keeps the cuts), **Edit** (Edit Section View: pick a new plane,
keeping the options) and Section Off. The agent bridge's `view.section` exec
sets a section by origin/normal and reports the interfering body ids.
Missing: rotate/tilt handles, fill patterns (hatching), background edges
only in 2D (bodies stay shaded behind the cut), sketch-on-datum while
sectioned, Saved Views.
**Feasibility:** [mesh-kernel OK] (clip plane + cap rendering in the Metal
renderer)

### 16.2 Isolate

**Spec:** Select item(s) → Isolate hides everything else; toggle off to
restore. Also filters History to the isolated items.
**Status:** 🟡 partial — Views → Isolate hides everything but the current
selection (per-item hidden override, no document mutation); Exit Isolate
restores the previous visibility. Missing: History filtering (no history
engine).
**Feasibility:** [mesh-kernel OK]

### 16.3 Measure

**Spec:** Measure mode opens a movable panel; selection info also shows at the
screen bottom without the mode. Data by selection: length (sum), area (sum),
volume (sum), radius/diameter (arc/circle/sphere/cone/cylinder), angle,
perpendicular angle, minimum distance, central distance (center of gravity for
bodies), parallel distance (incl. radial difference of concentric items),
X/Y/Z per-axis distances. Types: Object Measurements, Point-to-Point (notable
points; placed points movable), 3-Point Angle; optional X/Y/Z deltas; Pin to
Always Show keeps measurements as in-model annotations (appearance toggle);
hover a panel row to highlight the referenced geometry. Shift-click two faces
for a quick face-to-face distance.
**Status:** 🟡 partial — a selection info bar shows without any mode
(`SelectionInfoBar` + `MeasureKit`): face area, body volume
(signed-tetrahedron sum) + bounding box, sketch-entity length and
radius/diameter; and a palette Measure mode measures point-to-point
distance with X/Y/Z deltas over notable points (sketch snap points + body
vertices, cross markers + span line rendered in the overlay). **3-Point
Angle and Pin (2026-10-12):** the pill's type menu switches to 3-Point Angle
(first arm, corner, second arm → degrees, both arms drawn); **Pin** keeps the
current reading in the model as a labelled annotation
(`PinnedMeasurement`, undoable, saved in the project and the .os3d archive),
View ▸ Show Pinned Measurements hides them, and in Measure mode each label's
✕ unpins it (`PinnedMeasurementTests`, `MeasureUITests`). Missing: the
movable panel, Object Measurements as a type (the info bar covers it),
min-distance/central-distance, row-hover highlighting, and pins following
geometry that moves.
**Feasibility:** [mesh-kernel OK]

### 16.4 Display Modes

**Spec:** Toolbar menu; active shader labeled. Shaders: Wireframe, X-Ray
(semi-transparent), Shaded (default), Visualized (enhanced edges/silhouettes +
shadows). Surface Analysis: Zebra (continuity, Direction H/V, Scale),
Curvature Map (color gradient, Scale). Options: Show Edges, Show Hidden Edges
(see and select occluded edges).
**Surface Analysis (2026-10-12):** Display ▸ Surface Analysis ▸ Zebra
(reflection stripes, a break in a stripe's flow = a break in tangency) and
Curvature Map (normal change per unit surface from screen-space derivatives,
coloured by radius on a log scale: blue flat, green, yellow, red tight), in
the Metal and WebGL lit shaders alike; also in Command Search.
**Status:** 🟡 partial — a Views → Display submenu (labeled with the active
shader) switches between **Shaded** (lit fill + feature edges, the
default), **Shaded (No Edges)**, **Wireframe** (feature edges over a
depth-only prepass so hidden lines stay hidden), and **X-Ray** (translucent
fill, depth-read/no-write), plus a **Show Hidden Edges** toggle (extra
low-alpha edge pass with a reversed depth test — occluded edges render
faintly). Bodies stay selectable in every mode. **Tool Preview Opacity**
(Settings ▸ Graphics, 10–100 %, default 55 %) sets how solid a tool's
translucent preview draws. Zebra and Curvature Map are in Surface Analysis
(above). Missing: Visualized mode, Show Decals.
**Feasibility:** [mesh-kernel OK]

---

# 17. Settings / Preferences

**Spec:** Account (email, logout, subscription); General: Language (11
localizations), Theme System/Light/Dark, menu-label display, accent color,
Interface Left/Right (iPad), Single Key Action, keyboard-shortcut
customization, Undo/Redo Button Position, Circular Annotations Always Radius
| Radius and Diameter; Sketching: default Spline point type (Fit | Control),
Apple Pencil pressure preferences;
Import: advanced-preferences prompt toggle; Graphics: rendering quality,
Anti-Aliasing (Disabled | 2x | 4x MSAA),
tessellation quality Very High/High/Low (affects display + export meshes);
Navigation: presets, 2-Finger Rotation, zoom direction, start screen
(SpaceMouse settings live under Views — §7.5); Tutorial
mode (show touches/keys); Sync status + manual sync; About (version, terms,
usage-data opt-out); Account deletion. Units: mm/cm/m/in/ft; angle decimal or
fractional.
**Added (2026-10-12):** Mouse Navigation ▸ Navigation Preset (OpenShape3D,
SOLIDWORKS, Fusion, Onshape — what right / middle drags do, with Shift /
Control) and Reverse Scroll Direction; the mouse wheel now zooms and a
trackpad's two-finger scroll pans on iPad and Mac. Graphics ▸ Tessellation
Quality (applies at the next launch). Tutorial Mode ▸ Display Touches and
Clicks / Display Keyboard Shortcuts. All but Tessellation Quality on the web
too.
**Added (2026-10-13):** Interface ▸ **Selection Extension** (Shift-Click
Adds — the default — or Click Adds, where Shift-click selects just the one;
Shift-click itself is new on the iPad with a keyboard, the Mac and the web),
Interface ▸ **Menu Button Labels** (names under the toolbar icons; the bar
ignores label styles, so the titled form is drawn as its own stack and the
"…" overflow still lists every button), Interface ▸ **Start With** (Designs
Gallery, Last Opened Design, New Design — the first-run welcome and test
hooks come first; a deleted last design falls back to the gallery), and
Sketch Annotations ▸ **Default Spline Type** (Fit Point / Control Point).
All four on the web too (Start With remembers the last design in the
browser). Keyboard Shortcuts built 2026-10-13 (§8.4). Still missing: interface language.
**Status:** 🟡 partial — a Settings surface ships (`AppSettings`, Phase F
tranche 1): display Units (mm/cm/m/in/ft), Theme System/Light/Dark, Interface
Left/Right, and Anti-Aliasing (Disabled | 2x | 4x MSAA), persisted across
launches. Missing: everything else — language, accent colour, Single Key
Action (the model for it exists in `CommandRegistry`, §8.4, but no UI),
shortcut customization, spline point type, Pencil pressure, import
preferences, tessellation quality, navigation presets, tutorial mode, and the
account/sync/about sections.
**Feasibility:** app-local settings [mesh-kernel OK]; account/sync sections
[platform/service]

---

# 18. Numeric input & gizmo conventions (cross-cutting)

**Spec:** Any parameter label opens an input field (hover-and-type on
desktop; tap → numpad/calculator with check mark on touch — dimension boxes
open a pop-up calculator UI). Inline arithmetic
with + − × ÷ evaluates on Enter ("10+5" → 15; "x4" multiplies an angle);
period as decimal separator (comma errors). The input field also works as a
RUNNING-TOTAL calculator, summing successive entries (Staircase). Unit
suffixes and mixed units can be typed directly in fields ("25.4*5",
"1/20 m + (1/3) cm"). Tab cycles to the NEXT dimension field mid-creation
(rectangle width → Tab → height; pattern spacing → Tab → quantity). Gizmo
dimension labels accept the same input. Tool commit convention: tap empty
grid area = Done for adaptive-invoked tools.

**Operation-validity feedback (cross-cutting):** while dragging, tool arrows
render BLUE when the result is valid and turn RED when invalid, with a
top-of-screen failure banner ("the operation failed because the resulting
body wouldn't be valid"); a fillet drag stops at — and thereby reveals — the
maximum possible radius; failed fillets suggest "try adding more edges" as
the recovery (Primary and secondary fillets). Applies across Shell, Fillet,
Offset Face, and the boolean tools.
**Status:** 🟡 partial — numeric fields exist for extrude distance, revolve
angle, offset-plane distance, exact gizmo-arrow moves ("Move X/Y/Z"), scale
factor, and polygon side count (`NumericInputBar`); the primitive W/D/H
fields remain DEAD UI outside the `OS3D_DEBUG_SEED` hook. The
commit-on-empty-tap convention is unified: tapping empty grid commits both
profile extrudes and nonzero face pulls (§4.1). The validity-feedback layer
is seeded: the pull arrow renders RED when the pending extrude/revolve
result would fail (`ToolContext.isPendingValid` → `GizmoRenderer`), with
failures surfaced via an error alert (not yet a top banner). Missing:
calculator/expression parsing, numpad UI, hover-to-type, Tab cycling,
running totals, unit suffixes, labels on gizmo arrows and sketch elements.
**Feasibility:** [mesh-kernel OK]

---

# Status summary

| Area | ✅ | 🟡 | ❌ |
|---|---|---|---|
| Sketch menu (17) | 2 (Trim, Delete) | 13 (Line, Arc, Rectangle, Circle, Ellipse, Polygon, Offset Edge, Move/Rotate, Pattern, Text, Project, Symbol, Helix) | 2 (auto pen mode, Spline) |
| Sketch controls (7) | 0 | 3 (planes, snapping, notable points) | 4 |
| Constraints (14: menu, settings, 11 types, make-construction) | 1 (Make Construction) | 0 | 13 |
| Tools menu (16) | 0 | 9 (Extrude, Offset Face, Loft, Union, Subtract, Intersect, Split, Revolve, Sweep) | 7 |
| Transform (7) | 0 | 7 (all: gizmo, Translate, Rotate Around Axis, Scale, Align, Mirror, Pattern) | 0 |
| Insert/Construct (6) | 0 | 2 (Offset construction plane, Insert Image) | 4 |
| Navigation & views (5) | 0 | 4 (camera, Orientation Cube, views panel, grid) | 1 (peripherals) |
| Selection & gestures (4) | 0 | 3 (core selection, area select, Select Through) | 1 (keyboard/Command Search) |
| Adaptive UI (2) | 0 | 2 | 0 |
| History & parametrics (3) | 0 | 2 (direct modeling, Undo/Redo) | 1 |
| Items Manager (1) | 0 | 1 | 0 |
| Import/Export (2) | 0 | 2 (STL/DXF/image import; STL/OBJ/3MF/GLB/USDZ/DXF/PNG export) | 0 |
| Projects/Sync/Collab (5) | 0 | 2 (local gallery with folders, AR Quick Look preview) | 3 |
| Visualization (1) | 0 | 1 (materials-lite, ground shadow) | 0 |
| Drawings (1) | 0 | 0 | 1 |
| Modes & display (4) | 0 | 4 (Section, Isolate, Measure, display modes) | 0 |
| Settings (1) | 0 | 0 | 1 |
| Numeric input (1) | 0 | 1 | 0 |
| **Total (97)** | **3** | **56** | **38** |

(Counting caveats: §4.2's 🟡 rides the same code path as §4.1 — one behavior
counted under two Tools-menu entries; §9.1 remains a borderline partial,
flagged in its status note.)

The center of gravity of the gap: (a) the constraint solver, (b) the history
engine, (c) B-rep-only surface operations (fillet/chamfer/shell/offset-face/
replace-face), and (d) the remaining breadth: splines, construction axes,
keyboard shortcuts + Command Search, drawings, settings, and the
sync/sharing services. See `IMPLEMENTATION_PLAN.md` for sequencing.
