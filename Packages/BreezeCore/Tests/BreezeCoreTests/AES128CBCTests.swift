import XCTest
@testable import BreezeCore

final class AES128CBCTests: XCTestCase {
    func testZeroPadOnlyWhenUnaligned() {
        XCTAssertEqual(AES128CBC.zeroPad(Data()).count, 0)
        XCTAssertEqual(AES128CBC.zeroPad(Data(repeating: 0x11, count: 16)).count, 16)
        XCTAssertEqual(AES128CBC.zeroPad(Data(repeating: 0x11, count: 32)).count, 32)
        XCTAssertEqual(AES128CBC.zeroPad(Data(repeating: 0x11, count: 80)).count, 80)

        let fifteen = AES128CBC.zeroPad(Data(repeating: 0x11, count: 15))
        XCTAssertEqual(fifteen.count, 16)
        XCTAssertEqual(fifteen.last, 0x00)

        let seventeen = AES128CBC.zeroPad(Data(repeating: 0xAB, count: 17))
        XCTAssertEqual(seventeen.count, 32)
        XCTAssertEqual(seventeen.suffix(15), Data(repeating: 0, count: 15))
    }

    func testAlignedCiphertextIsNotPKCS7Padded() throws {
        // 已对齐的 16 / 32 / 80 字节若走 PKCS7 会多出一整块。
        let states = Broadlink.getACStates
        let statesCipher = try AES128CBC.encrypt(states, key: Broadlink.initKey, iv: Broadlink.iv)
        XCTAssertEqual(statesCipher.count, 16)
        XCTAssertHex(statesCipher, "bfe3d575067a2301e944f82b62d28515")

        let control = sampleState().controlPlaintext()
        XCTAssertEqual(control.count, 32)
        let controlCipher = try AES128CBC.encrypt(control, key: Broadlink.initKey, iv: Broadlink.iv)
        XCTAssertEqual(controlCipher.count, 32)
        XCTAssertHex(controlCipher, "6bb0e5ec1e09b2d8bc24e02af46f09b2a43aea09fcabfce7f3b08c00e89cbf44")

        let auth = AuthPayload.plaintext()
        XCTAssertEqual(auth.count, 80)
        let authCipher = try AES128CBC.encrypt(auth, key: Broadlink.initKey, iv: Broadlink.iv)
        XCTAssertEqual(authCipher.count, 80)
        XCTAssertHex(
            authCipher,
            """
            453452e7f92eda958344930835ef9a6d\
            fb692dc370b90443ac5cd63fbb53adfa\
            08814ca7f8cf417100328e570c3b86c9\
            4d05708449a389e29ae1045436a05bdd\
            dc02c161af1325e87e19b0f7d1ce068d
            """
        )
    }

    func testUnalignedInputIsZeroPaddedAndTrailingZeroSurvivesDecrypt() throws {
        let raw = Data(repeating: 0x11, count: 15)
        let cipher = try AES128CBC.encrypt(raw, key: Broadlink.initKey, iv: Broadlink.iv)
        XCTAssertEqual(cipher.count, 16)
        XCTAssertHex(cipher, "716cc43df2325069350e6df50573b53b")

        let decrypted = try AES128CBC.decrypt(cipher, key: Broadlink.initKey, iv: Broadlink.iv)
        XCTAssertEqual(decrypted.count, 16)
        XCTAssertEqual(decrypted.prefix(15), raw)
        XCTAssertEqual(decrypted.last, 0x00)
    }

    func testDecryptKeepsTrailingZerosOfAlignedPlaintext() throws {
        var plaintext = Data(repeating: 0x5A, count: 16)
        plaintext.replaceSubrange(12..<16, with: Data(repeating: 0, count: 4))
        let cipher = try AES128CBC.encrypt(plaintext, key: Broadlink.initKey, iv: Broadlink.iv)
        let decrypted = try AES128CBC.decrypt(cipher, key: Broadlink.initKey, iv: Broadlink.iv)
        XCTAssertEqual(decrypted, plaintext)
    }

    func testRejectsBadKeyIVAndUnalignedCiphertext() {
        XCTAssertThrowsError(try AES128CBC.encrypt(Data(count: 16), key: Data(count: 15), iv: Broadlink.iv)) { error in
            XCTAssertEqual(error as? BreezeError, .invalidKeySize)
        }
        XCTAssertThrowsError(try AES128CBC.encrypt(Data(count: 16), key: Broadlink.initKey, iv: Data(count: 15))) { error in
            XCTAssertEqual(error as? BreezeError, .invalidIVSize)
        }
        XCTAssertThrowsError(try AES128CBC.decrypt(Data(count: 15), key: Broadlink.initKey, iv: Broadlink.iv)) { error in
            XCTAssertEqual(error as? BreezeError, .invalidCiphertextLength)
        }
    }
}
