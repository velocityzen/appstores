import CZlib
import FP
import Foundation

/// Unpacks gzip, which sales and analytics reports come in.
enum Gzip {
    static let magic: [UInt8] = [0x1F, 0x8B]

    /// The most a report may unpack to, so a bad download cannot fill memory.
    static let limit = 512 * 1024 * 1024

    /// The unpacked bytes, or `data` as it is when it is not gzip: a server that marks the
    /// body with `Content-Encoding: gzip` has it unpacked on the way.
    static func unpacked(_ data: Data, limit: Int = limit) -> Result<Data, StoreError> {
        data.starts(with: magic) ? inflated([UInt8](data), limit: limit) : .success(data)
    }

    private static func inflated(_ input: [UInt8], limit: Int) -> Result<Data, StoreError> {
        var stream = z_stream()
        // 15 is the largest window; 16 more has zlib read a gzip header.
        guard
            inflateInit2_(&stream, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
                == Z_OK
        else { return .failure(.report("zlib did not start")) }
        defer { inflateEnd(&stream) }

        var input = input
        let count = input.count
        return input.withUnsafeMutableBufferPointer { bytes in
            stream.next_in = bytes.baseAddress
            stream.avail_in = UInt32(clamping: count)
            return drain(&stream, limit: limit)
        }
    }

    /// Reads to the end of the last gzip member: a file can hold several, one after another.
    private static func drain(_ stream: inout z_stream, limit: Int) -> Result<Data, StoreError> {
        var output = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let status = chunk.withUnsafeMutableBufferPointer { buffer in
                stream.next_out = buffer.baseAddress
                stream.avail_out = UInt32(buffer.count)
                return inflate(&stream, Z_NO_FLUSH)
            }
            output.append(contentsOf: chunk[..<(chunk.count - Int(stream.avail_out))])
            guard output.count <= limit else { return .failure(.report("it is too large")) }
            switch status {
                case Z_OK: continue
                case Z_STREAM_END where stream.avail_in > 0:
                    guard inflateReset(&stream) == Z_OK else {
                        return .failure(.report("damaged gzip data"))
                    }
                case Z_STREAM_END: return .success(output)
                case Z_BUF_ERROR: return .failure(.report("the gzip data is cut short"))
                default: return .failure(.report("damaged gzip data"))
            }
        }
    }
}
