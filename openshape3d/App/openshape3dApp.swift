//
//  openshape3dApp.swift
//  openshape3d
//

import SwiftUI
import SwiftData

@main
struct openshape3dApp: App {
    init() {
        // The AI-assistant control channel: listens only if the person switched
        // it on in Settings ▸ AI Assistant (or, in DEBUG, a developer launched
        // with OS3D_AGENT=1). Off by default — see `AgentServer`.
        AIControl.shared.launch()
        #if targetEnvironment(macCatalyst)
        SpaceMouseHIDMonitor.shared.start()
        #endif
        #if DEBUG
        MainStackWatch.startIfRequested()
        // Input-latency numbers from the first touch (`GET /v1/latency`).
        // Started once the window exists: it taps the window's touches.
        if ProcessInfo.processInfo.environment["OS3D_LATENCY"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                InteractionLatencyRecorder.shared.setRecording(true)
            }
        }
        #endif
    }

    /// The library, or why it would not open. A damaged store or a failed
    /// migration used to be a `fatalError` here: a crash on every launch,
    /// with deleting the app as the only way out. Now it is a screen
    /// (`LibraryRecoveryView`) that can try again or set the store aside.
    @State private var library = LibraryStore.atLaunch

    #if DEBUG
    /// Debug hook (`OS3D_RESET_STORE=1`): delete the SwiftData store before it
    /// is opened, so the app starts with ZERO projects.
    ///
    /// This exists for the UI suite. Every test launches with `OS3D_FRESH`,
    /// which creates a new document and never removes it, so the store grew by
    /// ~95 projects per full run — it was past 400 when this was written. That
    /// is not just clutter: a bigger store slows launch and save, which shifts
    /// focus and gesture timing, which is what turned fixed `sleep()`s and
    /// caret races into "only fails in the long serial run" flakes.
    ///
    /// It is DESTRUCTIVE and deliberately awkward to reach: `#if DEBUG` (so it
    /// cannot ship, matching the seed hooks) plus an explicit env var. Do not
    /// set it in a shell profile or a scheme you also use for real modelling —
    /// it deletes every saved design in that simulator or device.
    static func resetStoreIfRequested(at url: URL) {
        guard ProcessInfo.processInfo.environment["OS3D_RESET_STORE"] != nil else { return }
        // The sidecars are `<store>-wal` / `<store>-shm` (a suffix, not a path
        // extension), and leaving them behind next to a deleted store is how
        // you get a container that opens onto half-migrated garbage.
        let base = url.path
        for path in [base, base + "-wal", base + "-shm", base + "-journal"] {
            try? FileManager.default.removeItem(atPath: path)
        }
        print("[OS3D] OS3D_RESET_STORE: deleted the store at \(base)")
        // The UI suite shares one app container across launches, so a
        // preference one test flips — circular annotations, snap-to-grid,
        // the anchored-entity order, the palette side — leaks into every
        // later launch and makes the long serial run fail in ways the same
        // test passes alone (2026-09-13: "R1 mm" for "Ø1 mm", a symmetry
        // rail disabled). Start from the shipped defaults as well. Launch
        // arguments (`-os3d.snapToGrid NO`) live in the argument domain and
        // still apply; a test that relaunches WITHOUT this flag keeps what it
        // set, which is what the persistence tests check.
        if let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: domain)
            UserDefaults.standard.synchronize()
            print("[OS3D] OS3D_RESET_STORE: reset the \(domain) defaults")
        }
    }
    #endif

    var body: some Scene {
        WindowGroup {
            switch library {
            case .success(let container):
                ThemedRoot()
                    .macWindowSizing()
                    .modelContainer(container)
            case .failure(let error):
                LibraryRecoveryView(error: error) { library = LibraryStore.open() }
                    .macWindowSizing()
            }
        }
    }
}

private extension View {
    /// Mac Catalyst: give the window a sensible floor and opening size.
    ///
    /// A Catalyst window is freely resizable, and this is a CAD app — squeezed
    /// below iPhone width the bottom bars collapse into their stacked compact
    /// layout and the tool palette starts scrolling, which on a desktop reads
    /// as breakage rather than adaptation. The floor is just above the compact
    /// breakpoint so the regular-width layout always holds.
    @ViewBuilder
    func macWindowSizing() -> some View {
        #if targetEnvironment(macCatalyst)
        onAppear {
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene,
                      let restrictions = windowScene.sizeRestrictions
                else { continue }
                // Floor only — `maximumSize` is left at its default so the
                // window can still be zoomed to fill a large display.
                restrictions.minimumSize = CGSize(width: 900, height: 620)
            }
        }
        #else
        self
        #endif
    }
}

/// Opening the SwiftData library, and moving one that will not open out of
/// the way.
enum LibraryStore {
    static var schema: Schema {
        Schema([
            Project.self,
            ProjectFolder.self,
            PersistedBody.self,
            PersistedSketch.self,
            PersistedPlane.self,
            PersistedAxis.self,
            PersistedImage.self,
            PersistedSymbol.self,
            PersistedFeature.self,
            PersistedVariable.self,
        ])
    }

    static var configuration: ModelConfiguration {
        ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
    }

    /// The launch's one attempt. SwiftUI may build the `App` value more than
    /// once; the store must still be opened only once.
    static let atLaunch = open()

    static func open() -> Result<ModelContainer, Error> {
        let configuration = configuration
        #if DEBUG
        // Must run BEFORE the container opens.
        openshape3dApp.resetStoreIfRequested(at: configuration.url)
        if ProcessInfo.processInfo.environment["OS3D_DEBUG_LIBRARY_FAILURE"] != nil,
           !debugFailureShown {
            // The UI suite's way to the recovery screen: fail once, so
            // Try Again opens the real library.
            debugFailureShown = true
            return .failure(CocoaError(.fileReadCorruptFile))
        }
        #endif
        return Result { try ModelContainer(for: schema, configurations: [configuration]) }
    }

    #if DEBUG
    nonisolated(unsafe) private static var debugFailureShown = false
    #endif

    /// Move the store at `url` and its sidecars into a dated folder beside
    /// it, so the next open starts an empty library and the old one can
    /// still be recovered. Returns the folder, or nil when there was no
    /// store to move.
    @discardableResult
    nonisolated static func setAside(storeAt url: URL, now: Date = Date()) throws -> URL? {
        let fm = FileManager.default
        let files = ["", "-wal", "-shm", "-journal"]
            .map { URL(fileURLWithPath: url.path + $0) }
            .filter { fm.fileExists(atPath: $0.path) }
        guard !files.isEmpty else { return nil }
        let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "-")
        var folder = url.deletingLastPathComponent()
            .appendingPathComponent("Unreadable Library \(stamp)", isDirectory: true)
        var suffix = 2
        while fm.fileExists(atPath: folder.path) {
            folder = url.deletingLastPathComponent()
                .appendingPathComponent("Unreadable Library \(stamp) \(suffix)", isDirectory: true)
            suffix += 1
        }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files {
            try fm.moveItem(at: file, to: folder.appendingPathComponent(file.lastPathComponent))
        }
        return folder
    }
}

/// Shown in place of the app when the library will not open.
private struct LibraryRecoveryView: View {
    let error: Error
    let retry: () -> Void
    @State private var confirmingFresh = false
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Your designs could not be opened")
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            Text("The library on this device could not be read. Nothing has been deleted.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Text(failure ?? error.localizedDescription)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Button("Try Again", action: retry)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("LibraryRecoveryRetry")
            Button("Start With an Empty Library…") { confirmingFresh = true }
                .accessibilityIdentifier("LibraryRecoveryFresh")
        }
        .padding(32)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("Start with an empty library?", isPresented: $confirmingFresh) {
            Button("Start Empty", role: .destructive) {
                do {
                    try LibraryStore.setAside(storeAt: LibraryStore.configuration.url)
                    retry()
                } catch {
                    failure = error.localizedDescription
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current library is moved aside, not deleted, so it can still be recovered. The app then starts with no designs.")
        }
    }
}

/// Applies the user's theme preference app-wide; a separate view so the
/// `@Observable` settings read is tracked and re-themes live.
private struct ThemedRoot: View {
    private var settings = AppSettings.shared

    var body: some View {
        ProjectGalleryView()
            .preferredColorScheme(settings.theme.colorScheme)
    }
}

#if DEBUG
/// Wall-clock marks for the document-open path (2026-09-13 iPad report:
/// "any drawing takes a second or two to open"). Prints only; read them
/// over `devicectl device process launch --console`.
enum OpenTiming {
    nonisolated(unsafe) static var t0: CFAbsoluteTime = 0
    /// Quiet unless OS3D_OPEN_TIMING is set, so ordinary Debug runs and the
    /// UI suite's logs stay as they were.
    nonisolated static let enabled = ProcessInfo.processInfo.environment["OS3D_OPEN_TIMING"] != nil
    static func reset(_ label: String) {
        guard enabled else { return }
        t0 = CFAbsoluteTimeGetCurrent()
        print("[OS3D][open]     0.0 ms  \(label)")
    }
    static func mark(_ label: String) {
        guard enabled else { return }
        let now = CFAbsoluteTimeGetCurrent()
        if t0 == 0 { t0 = now }
        print(String(format: "[OS3D][open] %7.1f ms  %@", (now - t0) * 1000, label))
    }
}
#endif
