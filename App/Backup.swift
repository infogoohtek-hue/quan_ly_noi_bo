
import CommonCrypto
import CryptoKit
import Security
import SwiftUI
import TradeCore
import UniformTypeIdentifiers

extension UTType {
    static let tradeBackup = UTType(exportedAs: "vn.soxuatnhap.backup", conformingTo: .data)
}

struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.tradeBackup] }
    static let sizeLimit = 150 * 1024 * 1024
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, data.count <= Self.sizeLimit else {
            throw BusinessError("Tệp sao lưu không hợp lệ hoặc vượt quá 150 MB.")
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }

    static func read(from url: URL) throws -> Data {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        var coordinationError: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { file in
            result = Result {
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                let data = try handle.read(upToCount: sizeLimit + 1) ?? Data()
                guard !data.isEmpty && data.count <= sizeLimit else {
                    throw BusinessError("Tệp sao lưu phải dưới 150 MB và có nội dung.")
                }
                return data
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw BusinessError("Không mở được tệp sao lưu.") }
        return try result.get()
    }
}

enum BackupEncryption {
    private static let version = Data("SOXNK01".utf8)
    private static let saltLength = 16

    static func encrypt(_ snapshot: LedgerSnapshot, password: String) throws -> Data {
        guard password.count >= 12, password.utf8.count <= 1024 else {
            throw BusinessError("Mật khẩu sao lưu phải có ít nhất 12 ký tự và tối đa 1.024 byte.")
        }
        var salt = Data(count: saltLength)
        let status = salt.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            SecRandomCopyBytes(kSecRandomDefault, bytes.count, bytes.baseAddress!)
        }
        guard status == errSecSuccess else { throw BusinessError("Không tạo được khóa sao lưu.") }

        let plain = try JSONEncoder().encode(snapshot)
        let header = version + salt
        let key = try derive(password: password, salt: salt)
        let box = try AES.GCM.seal(plain, using: key, authenticating: header)
        guard let combined = box.combined, header.count + combined.count <= BackupFile.sizeLimit else {
            throw BusinessError("Tệp sao lưu vượt quá 150 MB.")
        }
        return header + combined
    }

    static func decrypt(_ data: Data, password: String) throws -> LedgerSnapshot {
        let headerLength = version.count + saltLength
        guard data.count > headerLength + 28, data.count <= BackupFile.sizeLimit,
              data.prefix(version.count) == version else {
            throw BusinessError("Định dạng tệp sao lưu không được hỗ trợ.")
        }
        let header = Data(data.prefix(headerLength))
        let salt = Data(header.suffix(saltLength))
        let key = try derive(password: password, salt: salt)
        let plain: Data
        do {
            let box = try AES.GCM.SealedBox(combined: Data(data.dropFirst(headerLength)))
            plain = try AES.GCM.open(box, using: key, authenticating: header)
        } catch {
            throw BusinessError("Mật khẩu không đúng hoặc tệp sao lưu đã bị hỏng.")
        }
        return try LedgerSnapshot.read(plain)
    }

    private static func derive(password: String, salt: Data) throws -> SymmetricKey {
        guard !password.isEmpty && password.utf8.count <= 1024 else {
            throw BusinessError("Nhập mật khẩu sao lưu hợp lệ.")
        }
        let characters = Array(password.precomposedStringWithCanonicalMapping.utf8CString)
        var bytes = [UInt8](repeating: 0, count: 32)
        let count = bytes.count
        let status = salt.withUnsafeBytes { rawSalt in
            characters.withUnsafeBufferPointer { secret in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2), secret.baseAddress, secret.count - 1,
                    rawSalt.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000,
                    &bytes, count
                )
            }
        }
        guard status == kCCSuccess else { throw BusinessError("Không dẫn xuất được khóa sao lưu.") }
        return SymmetricKey(data: bytes)
    }
}
