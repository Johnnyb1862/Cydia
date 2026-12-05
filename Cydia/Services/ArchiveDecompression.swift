//
//  ArchiveDecompression.swift
//  Cydia
//

import Foundation
import zlib

enum ArchiveDecompressionError: LocalizedError {
    case gzip(String)

    var errorDescription: String? {
        switch self {
        case .gzip(let message):
            return message
        }
    }
}

/// Decompresses a repository's package index with the system's zlib, which
/// every iOS this app supports carries. The compression formats zlib does not
/// read (xz, bzip2, zstd) answer with a clear error instead of a crash.
enum ArchiveDecompression {
    static func decompress(_ data: Data, path: String) throws -> Data {
        let lower = path.lowercased()
        if lower.hasSuffix(".gz") {
            return try gunzip(data)
        }
        if lower.hasSuffix(".xz") {
            throw RepoServiceError.unsupportedArchive("xz")
        }
        if lower.hasSuffix(".bz2") {
            throw RepoServiceError.unsupportedArchive("bzip2")
        }
        if lower.hasSuffix(".lzma") {
            throw RepoServiceError.unsupportedArchive("lzma")
        }
        if lower.hasSuffix(".zst") || lower.hasSuffix(".zstd") {
            throw RepoServiceError.unsupportedArchive("zstd")
        }
        return data
    }

    private static func gunzip(_ data: Data) throws -> Data {
        var stream = z_stream()
        let started = inflateInit2_(&stream, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard started == Z_OK else {
            throw ArchiveDecompressionError.gzip("zlib could not start (\(started)).")
        }
        defer { inflateEnd(&stream) }

        let chunkSize = 64 * 1024
        var chunk = [UInt8](repeating: 0, count: chunkSize)
        var output = Data()

        return try data.withUnsafeBytes { (input: UnsafeRawBufferPointer) throws -> Data in
            guard let base = input.bindMemory(to: Bytef.self).baseAddress else {
                throw ArchiveDecompressionError.gzip("The index was empty.")
            }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: base)
            stream.avail_in = uInt(input.count)

            while true {
                let status: Int32 = chunk.withUnsafeMutableBytes { buffer in
                    stream.next_out = buffer.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(chunk, count: produced)
                }
                if status == Z_STREAM_END {
                    break
                }
                guard status == Z_OK || status == Z_BUF_ERROR else {
                    throw ArchiveDecompressionError.gzip("zlib stopped with \(status).")
                }
            }
            return output
        }
    }
}
