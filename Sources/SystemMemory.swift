import AppKit
import Darwin

struct MacMemory {
    let used: UInt64
    let total: UInt64
    var percent: String { "\(Int((Double(used)*100/Double(total)).rounded()))%" }
    var gigabytes: String { String(format: "%.1f", Double(used)/1073741824) }
    var summary: String { "已用内存约 \(gigabytes) / \(total >> 30) GB  ·  \(percent)" }

    // Count internal, wired and physically compressed pages, excluding purgeable
    // pages and the file cache. No external process is needed to sample this.
    static func sample() -> Self? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let status = withUnsafeMutablePointer(to: &stats) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        let total = ProcessInfo.processInfo.physicalMemory
        guard status == KERN_SUCCESS, total > 0, vm_kernel_page_size > 0 else { return nil }
        let internalPages = UInt64(stats.internal_page_count - min(stats.internal_page_count, stats.purgeable_count))
        let pages = internalPages + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return Self(used: min(total, pages * UInt64(vm_kernel_page_size)), total: total)
    }
}
