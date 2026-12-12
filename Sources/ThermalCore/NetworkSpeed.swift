import Darwin
import Foundation

/// Bytes per second across the Mac's active Wi-Fi and Ethernet interfaces.
public struct NetworkSpeed: Equatable, Sendable {
    public let download: Double
    public let upload: Double

    public init(download: Double, upload: Double) {
        self.download = download
        self.upload = upload
    }
}

/// Confined to the application's serial sampling queue, alongside HardwareSampler.
public final class NetworkSpeedSampler: @unchecked Sendable {
    public struct Counters {
        let received: UInt64
        let sent: UInt64

        public init(received: UInt64, sent: UInt64) {
            self.received = received
            self.sent = sent
        }
    }

    private let lock = NSLock()
    private var previous: (time: TimeInterval, interfaces: [String: Counters])?

    public init() {}

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        previous = nil
    }

    public func sample() -> NetworkSpeed? {
        let interfaces = Self.readInterfaces()
        return record(interfaces, at: ProcessInfo.processInfo.systemUptime)
    }

    /// Compare each interface separately. Adding a USB adapter must never count
    /// its entire lifetime traffic as a burst in the current sampling interval.
    public func record(_ interfaces: [String: Counters]?, at time: TimeInterval) -> NetworkSpeed? {
        lock.lock()
        defer { lock.unlock() }
        guard let interfaces, !interfaces.isEmpty, time.isFinite else {
            previous = nil
            return nil
        }
        defer { previous = (time, interfaces) }
        guard let previous else { return nil }
        let elapsed = time - previous.time
        guard elapsed > 0, elapsed <= 15 else { return nil }
        var received = 0.0, sent = 0.0
        var matched = false
        for (name, current) in interfaces {
            guard let old = previous.interfaces[name],
                  current.received >= old.received, current.sent >= old.sent else { continue }
            received += Double(current.received - old.received)
            sent += Double(current.sent - old.sent)
            matched = true
        }
        guard matched else { return nil }
        return NetworkSpeed(download: received / elapsed, upload: sent / elapsed)
    }

    /// NET_RT_IFLIST2 provides 64-bit counters even on busy multi-gigabit links.
    /// Only count en* devices, excluding loopback, bridges and VPN tunnel copies.
    private static func readInterfaces() -> [String: Counters]? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        let count = UInt32(mib.count)
        var length = 0
        guard sysctl(&mib, count, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var data = Data(count: length)
        let result = data.withUnsafeMutableBytes { buffer in
            sysctl(&mib, count, buffer.baseAddress, &length, nil, 0)
        }
        guard result == 0, length <= data.count else { return nil }
        return data.withUnsafeBytes { buffer in
            var interfaces: [String: Counters] = [:]
            var offset = 0
            while offset < length {
                // All routing messages share the length, version and type prefix.
                guard length - offset >= 4 else { return nil }
                let size = Int(buffer.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard size >= 4, size <= length - offset else { return nil }
                defer { offset += size }
                guard buffer[offset + 3] == RTM_IFINFO2 else { continue }
                guard size >= MemoryLayout<if_msghdr2>.size else { return nil }
                let message = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                let active = IFF_UP | IFF_RUNNING
                guard message.ifm_flags & active == active else { continue }
                var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                guard if_indextoname(UInt32(message.ifm_index), &name) != nil else { continue }
                let device = String(cString: name)
                guard device.hasPrefix("en"), UInt(device.dropFirst(2)) != nil else { continue }
                interfaces[device] = Counters(received: message.ifm_data.ifi_ibytes,
                                              sent: message.ifm_data.ifi_obytes)
            }
            return interfaces
        }
    }
}
