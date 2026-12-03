//
//  LoadedImageSymbolicator.swift
//  Sentinel
//
//  Created by Nikola Simunko on 03.12.2026..
//

import Foundation
import MachO

/// Names MetricKit frames using the symbols of the images loaded in this process
///
/// MetricKit leaves its frames unsymbolicated. A report from this same build points into binaries that are loaded again
/// now (matched by their Mach-O UUID), so `dladdr` can name the functions without a dSYM. Binaries without symbols
/// (stripped release builds, redacted system frameworks) still can't be named.
struct LoadedImageSymbolicator {

    /// Load address (where the Mach-O header and so the `__TEXT` segment start) of every image, keyed by its UUID
    private let loadAddresses: [UUID: UInt]

    /// Reads the images loaded right now
    init() {
        var addresses = [UUID: UInt]()
        for index in 0..<_dyld_image_count() {
            guard
                let header = _dyld_get_image_header(index),
                let uuid = Self.uuid(of: header)
            else { continue }
            addresses[uuid] = UInt(bitPattern: header)
        }
        loadAddresses = addresses
    }

    /// The function at `offset` into the binary's `__TEXT` segment, as "function + offset into it";
    /// `nil` when the binary isn't loaded or has no symbol there
    func symbol(binaryUUID: String?, offset: UInt64?) -> String? {
        guard
            let binaryUUID,
            let uuid = UUID(uuidString: binaryUUID),
            let loadAddress = loadAddresses[uuid],
            let offset,
            let offsetInMemory = UInt(exactly: offset)
        else { return nil }

        let (addressValue, overflow) = loadAddress.addingReportingOverflow(offsetInMemory)
        guard !overflow, let address = UnsafeRawPointer(bitPattern: addressValue) else { return nil }

        var info = Dl_info()
        guard
            dladdr(address, &info) != 0,
            let namePointer = info.dli_sname,
            let symbolAddress = info.dli_saddr
        else { return nil }

        let name = String(cString: namePointer)
        // The shared cache hides the names of most system functions
        guard name != "<redacted>" else { return nil }

        let symbolOffset = addressValue - UInt(bitPattern: symbolAddress)
        return "\(Self.demangle(name)) + \(symbolOffset)"
    }
}

// MARK: - Mach-O UUID

extension LoadedImageSymbolicator {

    /// The `LC_UUID` of a 64-bit image; load commands start right after the `mach_header_64`
    static func uuid(of header: UnsafePointer<mach_header>) -> UUID? {
        guard header.pointee.magic == MH_MAGIC_64 else { return nil }

        var command = UnsafeRawPointer(header).advanced(by: MemoryLayout<mach_header_64>.size)
        for _ in 0..<header.pointee.ncmds {
            let loadCommand = command.loadUnaligned(as: load_command.self)
            if loadCommand.cmd == LC_UUID {
                return UUID(uuid: command.loadUnaligned(as: uuid_command.self).uuid)
            }
            command = command.advanced(by: Int(loadCommand.cmdsize))
        }
        return nil
    }
}

// MARK: - Demangling

extension LoadedImageSymbolicator {

    private typealias SwiftDemangle = @convention(c) (
        _ mangledName: UnsafePointer<CChar>?,
        _ mangledNameLength: Int,
        _ outputBuffer: UnsafeMutablePointer<CChar>?,
        _ outputBufferSize: UnsafeMutablePointer<Int>?,
        _ flags: UInt32
    ) -> UnsafeMutablePointer<CChar>?

    /// `swift_demangle` from the Swift runtime, looked up because it isn't in a public header
    private static let swiftDemangle: SwiftDemangle? = {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let function = dlsym(defaultHandle, "swift_demangle") else { return nil }
        return unsafeBitCast(function, to: SwiftDemangle.self)
    }()

    /// A demangled Swift symbol, or `name` itself when it isn't a Swift symbol
    static func demangle(_ name: String) -> String {
        guard
            let swiftDemangle,
            let demangled = name.withCString({ swiftDemangle($0, strlen($0), nil, nil, 0) })
        else { return name }

        defer { free(demangled) }
        return String(cString: demangled)
    }
}
