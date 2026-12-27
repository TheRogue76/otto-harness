import CGtk
import Foundation
import Glibc

@_silgen_name("_dispatch_get_main_queue_handle_4CF")
private func mainQueueHandle() -> Int32

@_silgen_name("_dispatch_main_queue_callback_4CF")
private func drainMainQueue(_ message: UnsafeMutableRawPointer?)

/// Runs Swift's main actor in GTK's loop, so that both share the main thread.
enum MainLoop {
    /// Has GTK's loop run what the main actor has to do, from now on.
    static func adoptMainActor() {
        unsafe g_unix_fd_add(mainQueueHandle(), G_IO_IN, { handle, _, _ in
            var count: UInt64 = 0
            _ = unsafe read(handle, &count, MemoryLayout<UInt64>.size)
            drainMainQueue(nil)
            return 1
        }, nil)
    }
}
