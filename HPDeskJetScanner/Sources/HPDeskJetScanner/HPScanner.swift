import Foundation
import CLibUSB

public struct ScannerDeviceDescriptor: Identifiable {
    public let id: String
    public let name: String
    public let vendorId: UInt16
    public let productId: UInt16
    public let serial: String
}

public struct ScanParameters: Sendable {
    public var resolution: Int = 300
    public var extentX: Int = 2480
    public var extentY: Int = 3507
    public var quality: Int = 0 // 0 = default high quality JPEG
    
    public init(resolution: Int = 300, extentX: Int = 2480, extentY: Int = 3507, quality: Int = 0) {
        self.resolution = resolution
        self.extentX = extentX
        self.extentY = extentY
        self.quality = quality
    }
}

public class HPScanner {
    public static let shared = HPScanner()
    
    public static let vid: UInt16 = 0x03F0
    public static let pid: UInt16 = 0x7611
    
    private var ctx: OpaquePointer? = nil
    private var handle: OpaquePointer? = nil
    private var dot4: Dot4? = nil
    
    public var isCancelled: Bool = false
    
    public init() {
        libusb_init(&ctx)
    }
    
    deinit {
        close()
        if let c = ctx {
            libusb_exit(c)
        }
    }
    
    public static func findConnectedDevice() -> ScannerDeviceDescriptor? {
        var localCtx: OpaquePointer? = nil
        guard libusb_init(&localCtx) == 0 else { return nil }
        defer { libusb_exit(localCtx) }
        
        var list: UnsafeMutablePointer<OpaquePointer?>? = nil
        let count = libusb_get_device_list(localCtx, &list)
        guard count > 0, let devList = list else { return nil }
        defer { libusb_free_device_list(devList, 1) }
        
        for i in 0..<count {
            guard let dev = devList[Int(i)] else { continue }
            var desc = libusb_device_descriptor()
            if libusb_get_device_descriptor(dev, &desc) == 0 {
                if desc.idVendor == vid && desc.idProduct == pid {
                    var serialStr = "HP-USB"
                    var openH: OpaquePointer? = nil
                    if libusb_open(dev, &openH) == 0, let h = openH {
                        var serialBuf = [UInt8](repeating: 0, count: 256)
                        let slen = libusb_get_string_descriptor_ascii(h, desc.iSerialNumber, &serialBuf, 256)
                        if slen > 0 {
                            serialStr = String(bytes: serialBuf.prefix(Int(slen)), encoding: .utf8) ?? serialStr
                        }
                        libusb_close(h)
                    }
                    return ScannerDeviceDescriptor(
                        id: "\(desc.idVendor):\(desc.idProduct):\(serialStr)",
                        name: "HP Deskjet F2400 series",
                        vendorId: desc.idVendor,
                        productId: desc.idProduct,
                        serial: serialStr
                    )
                }
            }
        }
        return nil
    }
    
    public func open() throws {
        guard let ctx = ctx else {
            throw NSError(domain: "HPScanner", code: 1, userInfo: [NSLocalizedDescriptionKey: "libusb context not initialized"])
        }
        
        // 1. Reset device
        if let initialHandle = libusb_open_device_with_vid_pid(ctx, Self.vid, Self.pid) {
            libusb_reset_device(initialHandle)
            libusb_close(initialHandle)
        } else {
            throw NSError(domain: "HPScanner", code: 2, userInfo: [NSLocalizedDescriptionKey: "Сканер HP DeskJet F2400 не найден на USB"])
        }
        
        // Wait for USB re-enumeration
        Thread.sleep(forTimeInterval: 2.0)
        
        guard let newHandle = libusb_open_device_with_vid_pid(ctx, Self.vid, Self.pid) else {
            throw NSError(domain: "HPScanner", code: 3, userInfo: [NSLocalizedDescriptionKey: "Не удалось переподключиться к сканеру после сброса"])
        }
        self.handle = newHandle
        
        _ = libusb_set_configuration(newHandle, 1)
        
        let r = libusb_claim_interface(newHandle, 2)
        guard r == 0 else {
            throw NSError(domain: "HPScanner", code: 4, userInfo: [NSLocalizedDescriptionKey: "Интерфейс сканера занят другим приложением (код \(r))"])
        }
        
        let d = Dot4(handle: newHandle, verbose: false)
        guard try d.startInit() else {
            throw NSError(domain: "HPScanner", code: 5, userInfo: [NSLocalizedDescriptionKey: "Сбой DOT4_INIT"])
        }
        guard try d.getSocket(service: "HP-SCAN") else {
            throw NSError(domain: "HPScanner", code: 6, userInfo: [NSLocalizedDescriptionKey: "Сокет HP-SCAN не найден"])
        }
        guard try d.openChannel() else {
            throw NSError(domain: "HPScanner", code: 7, userInfo: [NSLocalizedDescriptionKey: "Не удалось открыть канал HP-SCAN"])
        }
        d.drainInitialCredit()
        self.dot4 = d
    }
    
    public func close() {
        if let h = handle {
            libusb_release_interface(h, 2)
            libusb_close(h)
            handle = nil
        }
        dot4 = nil
    }
    
    func cmd(_ text: String, expectReply: Bool = false, timeout: UInt32 = 8000) throws -> Data? {
        guard let d = dot4 else { return nil }
        var full = Data([0x1b])
        full.append(text.data(using: .ascii)!)
        try d.sendData(full)
        if expectReply {
            let digits = text.filter { $0.isNumber }
            if let param = Int(digits) {
                return try d.readSCLReply(param: param, timeout: timeout)
            }
            throw NSError(domain: "SCLCommand", code: 8, userInfo: [NSLocalizedDescriptionKey: "Invalid inquiry: \(text)"])
        }
        return nil
    }
    
    public func performScan(params: ScanParameters, progress: @escaping (Int, String) -> Void) throws -> Data {
        isCancelled = false
        progress(0, "Инициализация USB соединения...")
        try open()
        defer {
            close()
        }
        
        guard let d = dot4 else {
            throw NSError(domain: "HPScanner", code: 9, userInfo: [NSLocalizedDescriptionKey: "Канал сканера не готов"])
        }
        
        progress(0, "Сброс и калибровка сканера...")
        _ = try cmd("E")
        Thread.sleep(forTimeInterval: 1.0)
        
        _ = try cmd("*f1H")
        _ = try cmd("*f0I")
        
        _ = try cmd("*s505E", expectReply: true)
        _ = try cmd("*m0S")
        _ = try cmd("*oE")
        _ = try cmd("*a2C") // JPEG compression
        _ = try cmd("*s259E", expectReply: true)
        _ = try cmd("*m\(params.quality)Q")
        _ = try cmd("*u0E")
        _ = try cmd("*a5T") // 24-bit RGB Color
        _ = try cmd("*a24G")
        _ = try cmd("*a0I")
        _ = try cmd("*a0M")
        
        _ = try cmd("*a\(params.resolution)R")
        _ = try cmd("*a\(params.resolution)S")
        _ = try cmd("*f0X")
        _ = try cmd("*f0Y")
        _ = try cmd("*f\(params.extentX)P")
        _ = try cmd("*f\(params.extentY)Q")
        
        _ = try cmd("*s1025E", expectReply: true)
        _ = try cmd("*s1026E", expectReply: true)
        _ = try cmd("*oE")
        
        progress(0, "Сканирование...")
        _ = try cmd("*f0S")
        
        var streamData = Data()
        let startTime = Date()
        var lastReceiveTime = Date()
        
        while !isCancelled {
            if Date().timeIntervalSince(startTime) > 240 {
                throw NSError(domain: "HPScanner", code: 10, userInfo: [NSLocalizedDescriptionKey: "Таймаут сканирования"])
            }
            guard let p = try d.readData(timeout: 5000) else {
                if !streamData.isEmpty && Date().timeIntervalSince(lastReceiveTime) > 8.0 {
                    break
                }
                if streamData.isEmpty && Date().timeIntervalSince(startTime) > 30.0 {
                    throw NSError(domain: "HPScanner", code: 11, userInfo: [NSLocalizedDescriptionKey: "Сканер не отправил данные"])
                }
                continue
            }
            
            lastReceiveTime = Date()
            streamData.append(p.payload)
            progress(streamData.count, "Сканирование: \(streamData.count / 1024) КБ...")
            
            // Look for JPEG SOI (FF D8) and EOI (FF D9)
            let soi = streamData.range(of: Data([0xFF, 0xD8]))
            if let soi = soi {
                let eoi = streamData.range(of: Data([0xFF, 0xD9]), in: (soi.upperBound)..<streamData.count)
                if let eoi = eoi {
                    let finalJPEG = streamData.subdata(in: soi.lowerBound..<eoi.upperBound)
                    _ = try? cmd("E")
                    _ = try? cmd("*f0H")
                    return finalJPEG
                }
            }
        }
        
        _ = try? cmd("E")
        _ = try? cmd("*f0H")
        if isCancelled {
            throw NSError(domain: "HPScanner", code: 12, userInfo: [NSLocalizedDescriptionKey: "Сканирование отменено"])
        }
        
        return streamData
    }
}
