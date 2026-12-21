import Foundation

enum RegistrarError: LocalizedError {
    case invalidInput
    case registrationFailed
    
    var errorDescription: String? {
        switch self {
        case .invalidInput:
            return "Thông tin IP, PSN Account ID hoặc mã PIN không hợp lệ."
        case .registrationFailed:
            return "Đăng ký thất bại. Hãy kiểm tra lại mã PIN 8 số trên màn hình PS5 và đảm bảo đang bật Remote Play."
        }
    }
}

struct Registrar {
    static func register(
        name: String,
        host: String,
        psnAccountIDBase64: String,
        pin: String,
        isPS5: Bool
    ) async throws -> SavedConsole {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAccountID = psnAccountIDBase64.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPin = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard !cleanHost.isEmpty, !cleanAccountID.isEmpty, cleanPin.count == 8 else {
            throw RegistrarError.invalidInput
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var registKeyBuffer = [CChar](repeating: 0, count: 32)
                var morningBuffer = [UInt8](repeating: 0, count: 16)
                
                let ok = cleanHost.withCString { hostPtr in
                    cleanAccountID.withCString { accPtr in
                        cleanPin.withCString { pinPtr in
                            chiaki_shim_register(
                                hostPtr,
                                accPtr,
                                pinPtr,
                                isPS5,
                                &registKeyBuffer,
                                registKeyBuffer.count,
                                &morningBuffer
                            )
                        }
                    }
                }
                
                if ok {
                    let registKey = String(cString: registKeyBuffer)
                    let morningData = Data(morningBuffer)
                    let consoleName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? (isPS5 ? "PlayStation 5" : "PlayStation 4")
                        : name.trimmingCharacters(in: .whitespacesAndNewlines)
                    
                    let saved = SavedConsole(
                        name: consoleName,
                        host: cleanHost,
                        registKey: registKey,
                        morning: morningData,
                        isPS5: isPS5
                    )
                    continuation.resume(returning: saved)
                } else {
                    continuation.resume(throwing: RegistrarError.registrationFailed)
                }
            }
        }
    }
}
