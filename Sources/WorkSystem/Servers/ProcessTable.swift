import Darwin
import Foundation
import WorkCore

struct ProcessStart: Equatable {
    var seconds: UInt64
    var microseconds: UInt64

    func isBefore(_ other: ProcessStart) -> Bool { (seconds, microseconds) < (other.seconds, other.microseconds) }
}

struct ProcessArguments {
    var executable: String
    var values: [String]
    var command: String { values.joined(separator: " ") }
}

struct ProcessEffort {
    var cpuNanoseconds: Double
    var memory: UInt64
}

enum ProcessTable {
    enum Presence: Equatable { case mine, someoneElses, missing }

    static func ownPIDs() -> [pid_t] {
        let owner = getuid()
        let needed = proc_listpids(UInt32(PROC_UID_ONLY), owner, nil, 0)
        guard needed > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(needed) / MemoryLayout<pid_t>.stride + 64)
        let filled = pids.withUnsafeMutableBytes { proc_listpids(UInt32(PROC_UID_ONLY), owner, $0.baseAddress, Int32($0.count)) }
        guard filled > 0 else { return [] }
        return pids.prefix(Int(filled) / MemoryLayout<pid_t>.stride).filter { $0 > 1 }
    }

    static func presence(of pid: pid_t) -> Presence {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else {
            return errno == ESRCH ? .missing : .someoneElses
        }
        if info.pbsi_status == UInt32(SZOMB) { return .missing }
        return info.pbsi_uid == getuid() && info.pbsi_ruid == getuid() ? .mine : .someoneElses
    }

    static func start(of pid: pid_t) -> ProcessStart? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == getuid(), info.pbi_ruid == getuid(), info.pbi_status != UInt32(SZOMB) else { return nil }
        return ProcessStart(seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec)
    }

    static func identity(of pid: pid_t) -> ProcessIdentity? {
        guard let start = start(of: pid), let arguments = arguments(of: pid), self.start(of: pid) == start else { return nil }
        return ProcessIdentity(pid: pid, startSeconds: start.seconds, startMicroseconds: start.microseconds, command: arguments.command)
    }

    static func link(of pid: pid_t) -> ProcessLink? {
        var request = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&request, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid else { return nil }
        let started = info.kp_proc.p_un.__p_starttime
        let short = withUnsafeBytes(of: &info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return ProcessLink(
            parent: info.kp_eproc.e_ppid,
            start: ProcessStart(seconds: UInt64(started.tv_sec), microseconds: UInt64(started.tv_usec)),
            name: executable(of: pid).map { ($0 as NSString).lastPathComponent } ?? short
        )
    }

    static func workingDirectory(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : path
    }

    static func listeningPorts(of pid: pid_t) -> [Int] {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return [] }
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(needed) / stride + 32)
        let filled = descriptors.withUnsafeMutableBytes {
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
        }
        guard filled > 0 else { return [] }
        var ports = Set<Int>()
        for descriptor in descriptors.prefix(Int(filled) / stride) where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            if let port = listeningPort(of: descriptor.proc_fd, in: pid) { ports.insert(port) }
        }
        return ports.sorted()
    }

    private static func listeningPort(of descriptor: Int32, in pid: pid_t) -> Int? {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDSOCKETINFO, &info, size) == size,
              info.psi.soi_kind == Int32(SOCKINFO_TCP),
              info.psi.soi_family == AF_INET || info.psi.soi_family == AF_INET6 else { return nil }
        let tcp = info.psi.soi_proto.pri_tcp
        guard tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { return nil }
        let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport)))
        return port == 0 ? nil : port
    }

    static func arguments(of pid: pid_t) -> ProcessArguments? {
        var request = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = argumentLimit
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: size, alignment: 16)
        defer { buffer.deallocate() }
        guard sysctl(&request, 3, buffer.baseAddress, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        let count = Int(buffer.load(as: Int32.self))
        let bytes = UnsafeRawBufferPointer(rebasing: buffer[MemoryLayout<Int32>.size..<size])
        var position = 0
        func next() -> String {
            let end = bytes[position...].firstIndex(of: 0) ?? bytes.endIndex
            defer { position = min(end + 1, bytes.endIndex) }
            return String(decoding: bytes[position..<end], as: UTF8.self)
        }
        let recorded = next()
        while position < bytes.endIndex, bytes[position] == 0 { position += 1 }
        var values: [String] = []
        while values.count < count, position < bytes.endIndex { values.append(next()) }
        while values.last?.isEmpty == true { values.removeLast() }
        return ProcessArguments(executable: executable(of: pid) ?? recorded, values: values)
    }

    private static let argumentLimit: Int = {
        var request = [CTL_KERN, KERN_ARGMAX]
        var limit: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctl(&request, 2, &limit, &size, nil, 0) == 0 && limit > 0 ? Int(limit) : 1 << 20
    }()

    private static func executable(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    static func effort(of pid: pid_t) -> ProcessEffort? {
        var usage = rusage_info_v0()
        let status = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V0, $0) }
        }
        guard status == 0 else { return nil }
        return ProcessEffort(
            cpuNanoseconds: Double(usage.ri_user_time + usage.ri_system_time) * nanosecondsPerTick,
            memory: usage.ri_phys_footprint
        )
    }

    private static let nanosecondsPerTick: Double = {
        var base = mach_timebase_info_data_t()
        guard mach_timebase_info(&base) == KERN_SUCCESS, base.denom > 0 else { return 1 }
        return Double(base.numer) / Double(base.denom)
    }()
}
