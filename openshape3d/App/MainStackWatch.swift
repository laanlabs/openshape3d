//
//  MainStackWatch.swift
//  openshape3d
//
//  How deep the main thread's stack gets, anywhere in the app. A device's
//  main thread has 1 MB of stack and the simulator and the Mac have 8 MB, so
//  a view chain that overflows on an iPhone runs fine everywhere a developer
//  normally looks (#165). Launch with `OS3D_STACK_WATCH=1` and every new peak
//  is logged with the frames that were on the stack:
//
//      [stack] peak 412 KB, 180 frames
//      [stack]   EditorView.viewportChrome(_:) …
//
//  A second thread stops the main thread a few thousand times a second, reads
//  its stack pointer and walks its frames. Debug builds only.
//

#if DEBUG
import Foundation
import Darwin

nonisolated enum MainStackWatch {
    /// Peaks under this are not worth a log line.
    private static let floorKB = 96
    private static let maxFrames = 400

    /// The same lines also go to `tmp/os3d-stack.log` in the app's container,
    /// for a run whose console nobody is reading (a UI test).
    private static let file: FileHandle? = {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("os3d-stack.log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return try? FileHandle(forWritingTo: url)
    }()

    private static func log(_ line: String) {
        NSLog("[stack] %@", line)
        file?.write(Data((line + "\n").utf8))
    }

    /// Call on the main thread.
    static func startIfRequested() {
        guard ProcessInfo.processInfo.environment["OS3D_STACK_WATCH"] != nil else { return }
        #if arch(arm64)
        let main = mach_thread_self()
        let top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        let size = UInt(pthread_get_stacksize_np(pthread_self()))
        let bottom = top - size
        log("watching the main thread (\(size / 1024) KB of stack)")
        let frames = UnsafeMutablePointer<UInt>.allocate(capacity: maxFrames)
        let thread = Thread {
            var peak = floorKB * 1024
            while true {
                usleep(150)
                guard thread_suspend(main) == KERN_SUCCESS else { continue }
                // Nothing here may allocate or lock: the main thread may hold
                // the allocator's lock while it is stopped.
                var state = arm_thread_state64_t()
                var count = mach_msg_type_number_t(
                    MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
                let result = withUnsafeMutablePointer(to: &state) {
                    $0.withMemoryRebound(to: natural_t.self, capacity: Int(count)) {
                        thread_get_state(main, ARM_THREAD_STATE64, $0, &count)
                    }
                }
                var used = 0
                var captured = 0
                if result == KERN_SUCCESS {
                    let sp = UInt(state.__sp)
                    if sp > bottom, sp <= top { used = Int(top - sp) }
                    if used > peak {
                        frames[0] = UInt(state.__pc)
                        captured = 1
                        var fp = UInt(state.__fp)
                        while captured < maxFrames, fp > bottom, fp < top - 16, fp % 8 == 0 {
                            let record = UnsafePointer<UInt>(bitPattern: fp)!
                            frames[captured] = record[1]
                            captured += 1
                            let next = record[0]
                            if next <= fp { break }
                            fp = next
                        }
                    }
                }
                thread_resume(main)
                guard used > peak else { continue }
                // Only a peak that is clearly higher: a new line per kilobyte
                // would drown the log.
                guard used > peak + 16 * 1024 || peak == floorKB * 1024 else { peak = used; continue }
                peak = used
                log("peak \(used / 1024) KB, \(captured) frames")
                var last = ""
                var shown = 0
                for index in 0..<captured {
                    // Strip pointer authentication bits before the lookup.
                    let address = frames[index] & 0x0000_007F_FFFF_FFFF
                    var info = Dl_info()
                    guard dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0,
                          let name = info.dli_sname else { continue }
                    let symbol = String(cString: name)
                    guard symbol != last else { continue }
                    last = symbol
                    let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
                    guard image.hasPrefix("openshape3d") else { continue }
                    log("  " + symbol)
                    shown += 1
                    if shown >= 60 { break }
                }
            }
        }
        thread.name = "os3d.stack-watch"
        thread.start()
        #endif
    }
}
#endif
