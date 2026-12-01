import CommonCrypto
import Foundation

/// AES-128-CBC。每次调用都是新的 CCCrypt 上下文，IV 不跨报文续链。
public enum AES128CBC {
    public static let blockSize = 16

    /// 仅当长度不是 16 的倍数时补 `0x00`。已对齐不再补一整块。
    public static func zeroPad(_ data: Data) -> Data {
        let remainder = data.count % blockSize
        guard remainder != 0 else { return data }
        var padded = data
        padded.append(contentsOf: repeatElement(UInt8(0), count: blockSize - remainder))
        return padded
    }

    public static func encrypt(_ plaintext: Data, key: Data, iv: Data) throws -> Data {
        try crypt(
            plaintext,
            key: key,
            iv: iv,
            operation: CCOperation(kCCEncrypt),
            zeroPadInput: true
        )
    }

    /// 不补位，也不剥尾部 `0x00`。那些字节是明文。
    public static func decrypt(_ ciphertext: Data, key: Data, iv: Data) throws -> Data {
        try crypt(
            ciphertext,
            key: key,
            iv: iv,
            operation: CCOperation(kCCDecrypt),
            zeroPadInput: false
        )
    }

    private static func crypt(
        _ input: Data,
        key: Data,
        iv: Data,
        operation: CCOperation,
        zeroPadInput: Bool
    ) throws -> Data {
        guard key.count == kCCKeySizeAES128 else { throw BreezeError.invalidKeySize }
        guard iv.count == kCCBlockSizeAES128 else { throw BreezeError.invalidIVSize }

        let source = zeroPadInput ? zeroPad(input) : input
        if source.count % blockSize != 0 {
            throw BreezeError.invalidCiphertextLength
        }
        if source.isEmpty {
            return Data()
        }

        let outputCount = source.count
        var output = Data(count: outputCount)
        var written = 0
        let status: CCCryptorStatus = output.withUnsafeMutableBytes { outRaw in
            source.withUnsafeBytes { inRaw in
                key.withUnsafeBytes { keyRaw in
                    iv.withUnsafeBytes { ivRaw -> CCCryptorStatus in
                        CCCrypt(
                            operation,
                            CCAlgorithm(kCCAlgorithmAES128),
                            CCOptions(0),
                            keyRaw.baseAddress,
                            kCCKeySizeAES128,
                            ivRaw.baseAddress,
                            inRaw.baseAddress,
                            source.count,
                            outRaw.baseAddress,
                            outputCount,
                            &written
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else {
            throw BreezeError.cryptoFailed(Int32(status))
        }
        // written 短于缓冲区时只丢掉未写出的尾部，不把已解密的 0x00 当成填充。
        if written != output.count {
            output.removeSubrange(written..<output.count)
        }
        return output
    }
}
