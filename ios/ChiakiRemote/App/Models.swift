import Foundation

struct SavedConsole: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var host: String          // IP LAN, IP WAN hoặc IP Tailscale
    var registKey: String     // Chuỗi hex 8 ký tự sau khi Register
    var morning: Data         // Server key 16 bytes
    var isPS5: Bool = true
}

struct DiscoveredConsole: Identifiable, Equatable {
    var id: String { "\(host)-\(hostId)" }
    var host: String
    var name: String
    var hostId: String
    var state: ConsolePowerState
    var isPS5: Bool
}

enum ConsolePowerState: Int {
    case unknown = 0
    case ready = 1
    case standby = 2
    
    var label: String {
        switch self {
        case .ready: return "Ready"
        case .standby: return "Standby"
        case .unknown: return "Offline"
        }
    }
}

struct StreamSettings: Codable {
    var resolutionWidth: Int = 1920
    var resolutionHeight: Int = 1080
    var fps: Int = 60
    var bitrate: Int = 15000
    
    // Các tùy chọn từ Chiaki-Up Preferences
    var discoveryEnabled: Bool = true
    var onScreenControlsEnabled: Bool = true
    var touchpadOnlyEnabled: Bool = false
    var rumbleEnabled: Bool = true
    var buttonHapticEnabled: Bool = true
    var swapCrossMoon: Bool = false
    var psButtonVisible: Bool = true
}

extension StreamSettings {
    enum CodingKeys: String, CodingKey {
        case resolutionWidth, resolutionHeight, fps, bitrate
        case discoveryEnabled, onScreenControlsEnabled, touchpadOnlyEnabled
        case rumbleEnabled, buttonHapticEnabled, swapCrossMoon, psButtonVisible
    }

    // Giải mã chịu thiếu khóa: cài đặt lưu từ bản cũ (chưa có trường mới) vẫn đọc được, không bị reset.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        resolutionWidth = try c.decodeIfPresent(Int.self, forKey: .resolutionWidth) ?? resolutionWidth
        resolutionHeight = try c.decodeIfPresent(Int.self, forKey: .resolutionHeight) ?? resolutionHeight
        fps = try c.decodeIfPresent(Int.self, forKey: .fps) ?? fps
        bitrate = try c.decodeIfPresent(Int.self, forKey: .bitrate) ?? bitrate
        discoveryEnabled = try c.decodeIfPresent(Bool.self, forKey: .discoveryEnabled) ?? discoveryEnabled
        onScreenControlsEnabled = try c.decodeIfPresent(Bool.self, forKey: .onScreenControlsEnabled) ?? onScreenControlsEnabled
        touchpadOnlyEnabled = try c.decodeIfPresent(Bool.self, forKey: .touchpadOnlyEnabled) ?? touchpadOnlyEnabled
        rumbleEnabled = try c.decodeIfPresent(Bool.self, forKey: .rumbleEnabled) ?? rumbleEnabled
        buttonHapticEnabled = try c.decodeIfPresent(Bool.self, forKey: .buttonHapticEnabled) ?? buttonHapticEnabled
        swapCrossMoon = try c.decodeIfPresent(Bool.self, forKey: .swapCrossMoon) ?? swapCrossMoon
        psButtonVisible = try c.decodeIfPresent(Bool.self, forKey: .psButtonVisible) ?? psButtonVisible
    }
}

@MainActor
class ConsoleStore: ObservableObject {
    @Published var consoles: [SavedConsole] = [] {
        didSet { saveConsoles() }
    }
    
    @Published var settings: StreamSettings = StreamSettings() {
        didSet { saveSettings() }
    }
    
    private let consolesKey = "chiaki_up_saved_consoles_v1"
    private let settingsKey = "chiaki_up_stream_settings_v1"
    
    init() {
        load()
    }
    
    func add(_ console: SavedConsole) {
        consoles.append(console)
    }
    
    func updateConsole(id: UUID, newName: String, newHost: String, isPS5: Bool) {
        guard let index = consoles.firstIndex(where: { $0.id == id }) else { return }
        consoles[index].name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        consoles[index].host = newHost.trimmingCharacters(in: .whitespacesAndNewlines)
        consoles[index].isPS5 = isPS5
    }
    
    func delete(id: UUID) {
        consoles.removeAll { $0.id == id }
    }
    
    private func saveConsoles() {
        if let data = try? JSONEncoder().encode(consoles) {
            UserDefaults.standard.set(data, forKey: consolesKey)
        }
    }
    
    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }
    
    private func load() {
        if let data = UserDefaults.standard.data(forKey: consolesKey),
           let decoded = try? JSONDecoder().decode([SavedConsole].self, from: data) {
            consoles = decoded
        }
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(StreamSettings.self, from: data) {
            settings = decoded
        }
    }
}
