import Foundation
import CLibUSB

public struct SCLReply {
    public let param: Int
    public let raw: Data
    public let stringValue: String
}

public class Dot4 {
    let handle: OpaquePointer
    let epOut: UInt8 = 0x06
    let epIn: UInt8 = 0x87
    
    var buf = Data()
    var sockid: UInt8 = 4
    var h2psize: Int = 262
    var p2hsize: Int = 16384
    var h2pcredit: Int = 0
    var p2hcredit: Int = 0
    var verbose: Bool = false
    
    public init(handle: OpaquePointer, verbose: Bool = false) {
        self.handle = handle
        self.verbose = verbose
    }
    
    func log(_ s: String) {
        if verbose {
            print(s)
        }
    }
    
    static func hdr(psid: UInt8, ssid: UInt8, length: UInt16, credit: UInt8 = 0, control: UInt8 = 0) -> Data {
        var d = Data(count: 6)
        d[0] = psid
        d[1] = ssid
        d[2] = UInt8(length >> 8)
        d[3] = UInt8(length & 0xff)
        d[4] = credit
        d[5] = control
        return d
    }
    
    func write(_ data: Data, timeout: UInt32 = 10000) throws {
        var transferred: Int32 = 0
        var bytes = [UInt8](data)
        let r = libusb_bulk_transfer(handle, epOut, &bytes, Int32(bytes.count), &transferred, timeout)
        guard r == 0 else {
            throw NSError(domain: "USBWriteError", code: Int(r), userInfo: [NSLocalizedDescriptionKey: "libusb_bulk_transfer write returned \(r)"])
        }
    }
    
    func fill(timeout: UInt32 = 5000) -> Bool {
        var chunk = [UInt8](repeating: 0, count: 262144)
        var transferred: Int32 = 0
        let r = libusb_bulk_transfer(handle, epIn, &chunk, Int32(chunk.count), &transferred, timeout)
        if r == 0 && transferred > 0 {
            buf.append(chunk, count: Int(transferred))
            return true
        }
        return false
    }
    
    public struct Packet {
        public let psid: UInt8
        public let ssid: UInt8
        public let length: UInt16
        public let credit: UInt8
        public let control: UInt8
        public let payload: Data
    }
    
    func packet(timeout: UInt32 = 5000) throws -> Packet {
        let deadline = Date().addingTimeInterval(Double(timeout) / 1000.0)
        while buf.count < 6 {
            if Date() > deadline {
                throw NSError(domain: "DOT4Timeout", code: -1, userInfo: [NSLocalizedDescriptionKey: "header timeout"])
            }
            let remaining = max(100, UInt32(deadline.timeIntervalSinceNow * 1000))
            _ = fill(timeout: remaining)
        }
        
        let psid = buf[0]
        let ssid = buf[1]
        let length = (UInt16(buf[2]) << 8) | UInt16(buf[3])
        let credit = buf[4]
        let control = buf[5]
        
        while buf.count < Int(length) {
            if Date() > deadline {
                throw NSError(domain: "DOT4Timeout", code: -2, userInfo: [NSLocalizedDescriptionKey: "payload timeout"])
            }
            let remaining = max(100, UInt32(deadline.timeIntervalSinceNow * 1000))
            _ = fill(timeout: remaining)
        }
        
        let payload = buf.subdata(in: 6..<Int(length))
        buf.removeSubrange(0..<Int(length))
        return Packet(psid: psid, ssid: ssid, length: length, credit: credit, control: control, payload: payload)
    }
    
    func sendReply(cmd: UInt8, psocket: UInt8, ssocket: UInt8, extra: Data = Data()) throws {
        var body = Data([cmd | 0x80, 0, psocket, ssocket])
        body.append(extra)
        var msg = Self.hdr(psid: 0, ssid: 0, length: UInt16(6 + body.count), credit: 1)
        msg.append(body)
        try write(msg)
    }
    
    func processReverse(_ p: Packet) throws -> Bool {
        if p.psid != 0 || p.ssid != 0 || p.payload.isEmpty {
            return false
        }
        let cmd = p.payload[0]
        if cmd == 3 { // DOT4_CREDIT
            if p.payload.count >= 5 {
                let val = (Int(p.payload[3]) << 8) | Int(p.payload[4])
                h2pcredit += val
                log("  [DOT4 credit +\(val) -> h2p=\(h2pcredit)]")
            }
            try sendReply(cmd: 3, psocket: p.payload.count > 1 ? p.payload[1] : 0, ssocket: p.payload.count > 2 ? p.payload[2] : 0)
            return true
        }
        if cmd == 4 { // DOT4_CREDIT_REQUEST
            try sendReply(cmd: 4, psocket: p.payload.count > 1 ? p.payload[1] : 0, ssocket: p.payload.count > 2 ? p.payload[2] : 0, extra: Data([0, 0]))
            return true
        }
        if cmd == 0x7F {
            log("  [DOT4 ERROR: \(p.payload as NSData)]")
            return true
        }
        try sendReply(cmd: cmd, psocket: p.payload.count > 1 ? p.payload[1] : 0, ssocket: p.payload.count > 2 ? p.payload[2] : 0)
        return true
    }
    
    func waitCredit(timeout: UInt32 = 20000) throws -> Bool {
        let deadline = Date().addingTimeInterval(Double(timeout) / 1000.0)
        while h2pcredit <= 0 && Date() < deadline {
            let remaining = max(200, UInt32(deadline.timeIntervalSinceNow * 1000))
            do {
                let p = try packet(timeout: remaining)
                if !(try processReverse(p)) {
                    var restored = Self.hdr(psid: p.psid, ssid: p.ssid, length: p.length, credit: p.credit, control: p.control)
                    restored.append(p.payload)
                    restored.append(buf)
                    buf = restored
                    break
                }
            } catch {
                break
            }
        }
        return h2pcredit > 0
    }
    
    public func startInit() throws -> Bool {
        var msg = Self.hdr(psid: 0, ssid: 0, length: 8, credit: 1)
        msg.append(Data([0, 0x20])) // DOT4_INIT
        try write(msg)
        let p = try packet(timeout: 5000)
        return p.payload.count >= 2 && p.payload[0] == 0x80 && p.payload[1] == 0
    }
    
    public func getSocket(service: String = "HP-SCAN") throws -> Bool {
        let svcData = service.data(using: .ascii)!
        var msg = Self.hdr(psid: 0, ssid: 0, length: UInt16(7 + svcData.count), credit: 1)
        msg.append(Data([9])) // DOT4_GET_SOCKET
        msg.append(svcData)
        try write(msg)
        let p = try packet(timeout: 5000)
        if p.payload.count >= 3 && p.payload[0] == (0x80 | 9) && p.payload[1] == 0 {
            sockid = p.payload[2]
            return true
        }
        return false
    }
    
    public func openChannel() throws -> Bool {
        var msg = Self.hdr(psid: 0, ssid: 0, length: 15, credit: 1)
        msg.append(Data([1, sockid, sockid, 0x40, 0x00, 0x40, 0x00, 0xff, 0xff])) // DOT4_OPEN_CHANNEL
        try write(msg)
        let p = try packet(timeout: 5000)
        if p.payload.count >= 12 && p.payload[0] == (0x80 | 1) && p.payload[1] == 0 {
            h2psize = (Int(p.payload[4]) << 8) | Int(p.payload[5])
            p2hsize = (Int(p.payload[6]) << 8) | Int(p.payload[7])
            return true
        }
        return false
    }
    
    public func drainInitialCredit() {
        while true {
            do {
                let p = try packet(timeout: 500)
                _ = try processReverse(p)
            } catch {
                break
            }
        }
    }
    
    public func sendData(_ data: Data, timeout: UInt32 = 20000) throws {
        let chunk = max(64, h2psize - 6)
        var offset = 0
        while offset < data.count {
            let end = min(offset + chunk, data.count)
            let part = data.subdata(in: offset..<end)
            guard try waitCredit(timeout: timeout) else {
                throw NSError(domain: "DOT4CreditTimeout", code: -3, userInfo: [NSLocalizedDescriptionKey: "no host->device credit"])
            }
            var msg = Self.hdr(psid: sockid, ssid: sockid, length: UInt16(part.count + 6))
            msg.append(part)
            try write(msg)
            h2pcredit -= 1
            offset = end
        }
    }
    
    public func grantCredit(n: UInt16 = 1, timeout: UInt32 = 5000) throws -> Bool {
        var msg = Self.hdr(psid: 0, ssid: 0, length: 11, credit: 1)
        msg.append(Data([3, sockid, sockid, UInt8(n >> 8), UInt8(n & 0xff)]))
        try write(msg)
        let deadline = Date().addingTimeInterval(Double(timeout) / 1000.0)
        while Date() < deadline {
            let remaining = max(200, UInt32(deadline.timeIntervalSinceNow * 1000))
            let p = try packet(timeout: remaining)
            if p.psid == 0 && p.ssid == 0 && p.payload.count >= 2 && p.payload[0] == (0x80 | 3) {
                p2hcredit += Int(n)
                return true
            }
            _ = try processReverse(p)
        }
        return false
    }
    
    public func readData(timeout: UInt32 = 5000) throws -> Packet? {
        if p2hcredit <= 0 {
            guard try grantCredit(n: 1, timeout: timeout) else {
                return nil
            }
        }
        let deadline = Date().addingTimeInterval(Double(timeout) / 1000.0)
        while Date() < deadline {
            let remaining = max(200, UInt32(deadline.timeIntervalSinceNow * 1000))
            do {
                let p = try packet(timeout: remaining)
                if p.psid == sockid && p.ssid == sockid {
                    p2hcredit -= 1
                    if p.credit > 0 {
                        h2pcredit += Int(p.credit)
                    }
                    return p
                }
                _ = try processReverse(p)
            } catch {
                return nil
            }
        }
        return nil
    }
    
    static func sclComplete(data: Data, param: Int) -> (Bool, Data?) {
        let prefixStr = "\u{1b}*s\(param)"
        guard let prefix = prefixStr.data(using: .ascii), data.starts(with: prefix) else {
            return (false, nil)
        }
        var i = prefix.count
        guard i < data.count, data[i] == UInt8(ascii: "d") else {
            return (false, nil)
        }
        i += 1
        guard i < data.count else { return (false, nil) }
        if data[i] == UInt8(ascii: "N") { // null / unsupported
            return (true, data.subdata(in: 0..<(i + 1)))
        }
        var j = i
        while j < data.count && data[j] >= UInt8(ascii: "0") && data[j] <= UInt8(ascii: "9") {
            j += 1
        }
        guard j > i && j < data.count else { return (false, nil) }
        guard let numStr = String(data: data.subdata(in: i..<j), encoding: .ascii),
              let value = Int(numStr) else {
            return (false, nil)
        }
        let term = data[j]
        if term == UInt8(ascii: "V") { // integer response
            return (true, data.subdata(in: 0..<(j + 1)))
        }
        if term == UInt8(ascii: "W") { // binary response of `value` bytes
            let end = j + 1 + value
            if data.count >= end {
                return (true, data.subdata(in: 0..<end))
            }
            return (false, nil)
        }
        return (false, nil)
    }
    
    public func readSCLReply(param: Int, timeout: UInt32 = 8000) throws -> Data {
        var acc = Data()
        let deadline = Date().addingTimeInterval(Double(timeout) / 1000.0)
        while Date() < deadline {
            let remaining = max(200, UInt32(deadline.timeIntervalSinceNow * 1000))
            if let p = try readData(timeout: remaining) {
                acc.append(p.payload)
                let (complete, reply) = Self.sclComplete(data: acc, param: param)
                if complete, let rep = reply {
                    return rep
                }
            }
        }
        throw NSError(domain: "SCLReplyTimeout", code: -4, userInfo: [NSLocalizedDescriptionKey: "Incomplete reply to *s\(param)E: \(acc as NSData)"])
    }
}
