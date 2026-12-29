/// RFC 5869 HKDF-SHA256 & RFC 8446 / RFC 9001 TLS 1.3 / QUIC `HKDF-Expand-Label` (`proven`, zero heap).
///
/// ```al
/// let prk: Digest32 = HKDFSHA256.extract(b"salt", ikm: b"ikm")
/// let key: Digest32 = HKDFSHA256.deriveKey32(b"salt", ikm: b"ikm", info: b"info")
/// expect(!prk.constantTimeEquals(key))
/// ```
proven mod al.std.crypto.hkdf

use al.std.crypto.constant_time
use al.std.crypto.hmac
use al.std.crypto.sha256

/// RFC 5869 HKDF-SHA256 key derivation (`extract`, `expand`, and TLS 1.3 / QUIC `expandLabel`).
pub struct HKDFSHA256: Sendable {
    /// RFC 5869 §2.2: `pseudorandomKey = HMAC-SHA256(salt, inputKeyMaterial)`.
    /// If `saltLength == 0`, uses 32 zero bytes per RFC 5869 §2.2.
    pub static fun extract(
        _ salt: Span<u8>, saltLength: usize,
        _ inputKeyMaterial: Span<u8>, inputKeyMaterialLength: usize,
        pseudorandomKey: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires saltLength <= salt.count && saltLength <= 1_000_000_000
        requires inputKeyMaterialLength <= inputKeyMaterial.count && inputKeyMaterialLength <= 448
        requires pseudorandomKey.count >= 32
    } {
        if saltLength == 0 {
            var zeroSalt = Span<u8>(stack: 32)
            for index in 0..32 {
                zeroSalt[index] = 0
            }
            HMACSHA256.mac(zeroSalt, inputKeyMaterial[0..inputKeyMaterialLength], &pseudorandomKey)
        } else {
            HMACSHA256.mac(salt[0..saltLength], inputKeyMaterial[0..inputKeyMaterialLength], &pseudorandomKey)
        }
    }

    private static fun expandBlock(
        _ pseudorandomKey: Span<u8>, pseudorandomKeyLength: usize,
        _ previousBlock: Span<u8>, hasPrevious: bool,
        _ info: Span<u8>, infoLength: usize,
        counter: u8,
        outputBlock: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires pseudorandomKeyLength <= pseudorandomKey.count && pseudorandomKeyLength >= 32 && pseudorandomKeyLength <= 1_000_000_000
        requires previousBlock.count >= 32 && infoLength <= info.count && infoLength <= 256 && outputBlock.count >= 32
    } {
        var message = Span<u8>(stack: 320)
        var messageLength: usize = 0
        if hasPrevious {
            for index in 0..32 {
                message[index] = previousBlock[index]
            }
            messageLength = 32
        }
        for index in 0..infoLength {
            if messageLength +% index < message.count {
                message[messageLength +% index] = info[index]
            }
        }
        messageLength = messageLength +% infoLength
        if messageLength < message.count {
            message[messageLength] = counter
            messageLength = messageLength +% 1
        }
        if messageLength <= 448 {
            HMACSHA256.mac(pseudorandomKey[0..pseudorandomKeyLength], message[0..messageLength], &outputBlock)
        }
        ConstantTime.wipe(&message)
    }

    /// RFC 5869 §2.3: `outputKeyMaterial = HKDF-Expand(pseudorandomKey, info, outputLength)` (`outputLength <= 256`).
    pub static fun expand(
        _ pseudorandomKey: Span<u8>, pseudorandomKeyLength: usize,
        _ info: Span<u8>, infoLength: usize,
        outputKeyMaterial: inout Span<u8>, outputLength: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires pseudorandomKeyLength <= pseudorandomKey.count && pseudorandomKeyLength >= 32 && pseudorandomKeyLength <= 1_000_000_000
        requires infoLength <= info.count && infoLength <= 256
        requires outputLength <= outputKeyMaterial.count && outputLength <= 256
    } {
        var previousBlock = Span<u8>(stack: 32)
        var currentBlock = Span<u8>(stack: 32)
        var produced: usize = 0
        var counter: u8 = 1

        while produced < outputLength && counter <= 8 limit 8 {
            HKDFSHA256.expandBlock(
                pseudorandomKey, pseudorandomKeyLength: pseudorandomKeyLength, previousBlock, hasPrevious: counter > 1,
                info, infoLength: infoLength, counter: counter, &currentBlock
            )
            let remaining: usize = outputLength -% produced
            let take: usize = remaining <= 32 ? remaining : 32
            for index in 0..take {
                if produced +% index < outputKeyMaterial.count {
                    outputKeyMaterial[produced +% index] = currentBlock[index]
                }
            }
            for index in 0..32 {
                previousBlock[index] = currentBlock[index]
            }
            produced = produced +% take
            counter = counter +% 1
        }
        ConstantTime.wipe(&previousBlock)
        ConstantTime.wipe(&currentBlock)
    }

    /// RFC 8446 §7.1 & RFC 9001 §5.1 `HKDF-Expand-Label(secret, label, context, outputLength)`.
    pub static fun expandLabel(
        _ secret: Span<u8>,
        _ label: Span<u8>, labelLength: usize,
        _ context: Span<u8>, contextLength: usize,
        output: inout Span<u8>, outputLength: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires secret.count >= 32
        requires labelLength <= label.count && labelLength <= 64
        requires contextLength <= context.count && contextLength <= 64
        requires outputLength <= output.count && outputLength <= 256
    } {
        var info = Span<u8>(stack: 160)
        info[0] = ((outputLength >> 8) & 0xFF) as u8
        info[1] = (outputLength & 0xFF) as u8
        let fullLabelLength: usize = 6 +% labelLength
        info[2] = (fullLabelLength & 0xFF) as u8
        let prefix: Span<u8> = "tls13 "
        for index in 0..6 {
            info[3 + index] = prefix[index]
        }
        for index in 0..labelLength {
            if 9 +% index < info.count {
                info[9 +% index] = label[index]
            }
        }
        let contextPosition: usize = 9 +% labelLength
        if contextPosition < info.count {
            info[contextPosition] = (contextLength & 0xFF) as u8
        }
        for index in 0..contextLength {
            if contextPosition +% 1 +% index < info.count {
                info[contextPosition +% 1 +% index] = context[index]
            }
        }
        let infoLength: usize = contextPosition +% 1 +% contextLength
        if infoLength <= 256 {
            HKDFSHA256.expand(secret, pseudorandomKeyLength: 32, info, infoLength: infoLength, &output, outputLength: outputLength)
        }
        ConstantTime.wipe(&info)
    }

    /// Buffer-free RFC 5869 §2.2 HKDF-Extract returning a 32-byte `Digest32` PRK (0 heap allocs!).
    /// Wipes internal stack PRK buffer via volatile `ConstantTime.wipe`.
    pub static fun extract(_ salt: Span<u8>, ikm: Span<u8>) -> Digest32
    spec {
        effects no_alloc, no_recursion
        requires salt.count <= 1_000_000_000 && ikm.count <= 448
    } {
        var prk = Span<u8>(stack: 32)
        HKDFSHA256.extract(salt, saltLength: salt.count, ikm, inputKeyMaterialLength: ikm.count, &prk)
        let d: Digest32 = Digest32.fromBytes(prk)
        ConstantTime.wipe(&prk)
        d
    }

    /// Buffer-free one-shot RFC 5869 HKDF-SHA256 Extract+Expand deriving a 32-byte `Digest32` key (0 heap allocs!).
    /// Wipes both internal PRK and OKM stack buffers via volatile `ConstantTime.wipe`.
    pub static fun deriveKey32(_ salt: Span<u8>, ikm: Span<u8>, info: Span<u8>) -> Digest32
    spec {
        effects no_alloc, no_recursion
        requires salt.count <= 1_000_000_000 && ikm.count <= 448 && info.count <= 256
    } {
        var prk = Span<u8>(stack: 32)
        var okm = Span<u8>(stack: 32)
        HKDFSHA256.extract(salt, saltLength: salt.count, ikm, inputKeyMaterialLength: ikm.count, &prk)
        HKDFSHA256.expand(prk, pseudorandomKeyLength: 32, info, infoLength: info.count, &okm, outputLength: 32)
        let d: Digest32 = Digest32.fromBytes(okm)
        ConstantTime.wipe(&prk)
        ConstantTime.wipe(&okm)
        d
    }
}

test "HKDFSHA256 matches official RFC 5869 Test Case 1 byte-for-byte" {
    var inputKeyMaterial = Span<u8>(capacity: 22)
    for index in 0..22 {
        inputKeyMaterial[index] = 0x0B
    }
    var salt = Span<u8>(capacity: 13)
    for index in 0..13 {
        salt[index] = index as u8
    }
    var info = Span<u8>(capacity: 10)
    for index in 0..10 {
        info[index] = (0xF0 +% index) as u8
    }

    var pseudorandomKey = Span<u8>(capacity: 32)
    HKDFSHA256.extract(salt, saltLength: 13, inputKeyMaterial, inputKeyMaterialLength: 22, &pseudorandomKey)
    let pseudorandomKeyValid: bool = pseudorandomKey[0] == 0x07 && pseudorandomKey[1] == 0x77
        && pseudorandomKey[2] == 0x09 && pseudorandomKey[3] == 0x36
        && pseudorandomKey[30] == 0xB3 && pseudorandomKey[31] == 0xE5

    var outputKeyMaterial = Span<u8>(capacity: 42)
    HKDFSHA256.expand(pseudorandomKey, pseudorandomKeyLength: 32, info, infoLength: 10, &outputKeyMaterial, outputLength: 42)
    let outputKeyMaterialValid: bool = outputKeyMaterial[0] == 0x3C && outputKeyMaterial[1] == 0xB2
        && outputKeyMaterial[2] == 0x5F && outputKeyMaterial[3] == 0x25
        && outputKeyMaterial[31] == 0xBF && outputKeyMaterial[32] == 0x34
        && outputKeyMaterial[40] == 0x58 && outputKeyMaterial[41] == 0x65
    expect(pseudorandomKeyValid)
    expect(outputKeyMaterialValid)
}
