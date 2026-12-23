import SwiftUI

struct ConsoleListView: View {
    @StateObject private var store = ConsoleStore()
    @StateObject private var discovery = DiscoveryManager()
    
    @State private var showingAddSheet = false
    @State private var showingSettingsSheet = false
    @State private var editingConsole: SavedConsole?
    @State private var activeStreamConsole: SavedConsole?
    @State private var prefillAddHost: String = ""
    @State private var prefillAddName: String = "PlayStation 5"
    @State private var prefillAddIsPS5: Bool = true
    
    @State private var toastMessage: String?
    @State private var wakingConsoleID: UUID?

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.07, green: 0.08, blue: 0.10)
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !store.consoles.isEmpty {
                            Text("Registered Consoles (\(store.consoles.count))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.gray)
                                .padding(.horizontal, 4)
                            
                            ForEach(store.consoles) { console in
                                let matchedDiscovered = discovery.discoveredConsoles.first(where: { $0.host == console.host })
                                ConsoleCardView(
                                    console: console,
                                    powerState: matchedDiscovered?.state ?? .unknown,
                                    isWaking: wakingConsoleID == console.id,
                                    onConnect: {
                                        if matchedDiscovered?.state == .standby {
                                            sendWakePacket(to: console)
                                        } else {
                                            activeStreamConsole = console
                                        }
                                    },
                                    onWake: { sendWakePacket(to: console) },
                                    onEdit: { editingConsole = console },
                                    onDelete: { store.delete(id: console.id) }
                                )
                            }
                        }
                        
                        if store.settings.discoveryEnabled {
                            HStack {
                                Text("Discovered Consoles")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.gray)
                                Spacer()
                                if discovery.isDiscovering {
                                    ProgressView()
                                        .scaleEffect(0.75)
                                }
                            }
                            .padding(.horizontal, 4)
                            
                            if discovery.discoveredConsoles.isEmpty {
                                Text("No consoles discovered yet on local network.")
                                    .font(.footnote)
                                    .foregroundColor(.gray.opacity(0.8))
                                    .padding()
                                    .frame(maxWidth: .infinity)
                                    .background(Color.white.opacity(0.04))
                                    .cornerRadius(12)
                            } else {
                                ForEach(discovery.discoveredConsoles) { disc in
                                    DiscoveredCardView(
                                        discovered: disc,
                                        isRegistered: store.consoles.contains(where: { $0.host == disc.host }),
                                        onRegisterTap: {
                                            prefillAddHost = disc.host
                                            prefillAddName = disc.name
                                            prefillAddIsPS5 = disc.isPS5
                                            showingAddSheet = true
                                        }
                                    )
                                }
                            }
                        }
                        
                        if store.consoles.isEmpty && discovery.discoveredConsoles.isEmpty {
                            emptyStateView
                        }
                    }
                    .padding()
                }
                
                if let toast = toastMessage {
                    VStack {
                        Spacer()
                        Text(toast)
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.blue.opacity(0.92))
                            .cornerRadius(20)
                            .shadow(radius: 8)
                            .padding(.bottom, 24)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("Chiaki-Up")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(Color(red: 0.09, green: 0.10, blue: 0.13), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingSettingsSheet = true } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundColor(.gray)
                    }
                }
                
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        store.settings.discoveryEnabled.toggle()
                        if store.settings.discoveryEnabled {
                            discovery.start()
                        } else {
                            discovery.stop()
                        }
                    } label: {
                        Image(systemName: store.settings.discoveryEnabled ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                            .foregroundColor(store.settings.discoveryEnabled ? .green : .gray)
                    }
                    
                    Button {
                        prefillAddHost = ""
                        prefillAddName = "PlayStation 5"
                        prefillAddIsPS5 = true
                        showingAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundColor(Color(red: 0.25, green: 0.62, blue: 1.0))
                    }
                }
            }
            .onAppear {
                if store.settings.discoveryEnabled {
                    discovery.start()
                }
            }
            .onDisappear {
                discovery.stop()
            }
            .sheet(isPresented: $showingAddSheet) {
                AddConsoleSheet(
                    initialName: prefillAddName,
                    initialHost: prefillAddHost,
                    initialIsPS5: prefillAddIsPS5
                ) { newConsole in
                    store.add(newConsole)
                    showToast("Regist successful: \(newConsole.name)")
                }
            }
            .sheet(isPresented: $showingSettingsSheet) {
                StreamSettingsSheet(settings: $store.settings)
            }
            .sheet(item: $editingConsole) { console in
                EditConsoleSheet(
                    console: console,
                    discoveredHosts: discovery.discoveredConsoles.map { $0.host }
                ) { newName, newHost, isPS5 in
                    store.updateConsole(
                        id: console.id,
                        newName: newName,
                        newHost: newHost,
                        isPS5: isPS5
                    )
                    showToast("Updated host: \(newHost)")
                }
            }
            .fullScreenCover(item: $activeStreamConsole) { console in
                StreamView(console: console, settings: $store.settings)
            }
        }
        .preferredColorScheme(.dark)
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "playstation.logo")
                .font(.system(size: 52))
                .foregroundColor(.gray)
            Text("No Consoles registered.")
                .font(.headline)
                .foregroundColor(.white)
            Text("No consoles added yet. Enable Discovery to automatically find consoles on your local network or tap + to add manually.")
                .font(.footnote)
                .foregroundColor(.gray)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .padding(.top, 32)
    }
    
    private func sendWakePacket(to console: SavedConsole) {
        wakingConsoleID = console.id
        DispatchQueue.global(qos: .userInitiated).async {
            let success = console.host.withCString { hostPtr in
                console.registKey.withCString { keyPtr in
                    chiaki_shim_wakeup(hostPtr, keyPtr, console.isPS5)
                }
            }

            Task { @MainActor in
                wakingConsoleID = nil
                if success {
                    showToast("Wakeup packet sent to \(console.name) (\(console.host))")
                } else {
                    showToast("Failed to send Wakeup packet.")
                }
            }
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toastMessage = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            withAnimation {
                if toastMessage == text { toastMessage = nil }
            }
        }
    }
}

struct DiscoveredCardView: View {
    let discovered: DiscoveredConsole
    let isRegistered: Bool
    let onRegisterTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "playstation.logo")
                .font(.title2)
                .foregroundColor(discovered.state == .ready ? .green : .orange)
                .frame(width: 42, height: 42)
                .background(Color.white.opacity(0.06))
                .cornerRadius(10)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(discovered.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text(discovered.state.label)
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(discovered.state == .ready ? Color.green.opacity(0.2) : Color.orange.opacity(0.2))
                        .foregroundColor(discovered.state == .ready ? .green : .orange)
                        .cornerRadius(4)
                }
                Text("Host: \(discovered.host)")
                    .font(.caption.monospaced())
                    .foregroundColor(.gray)
            }

            Spacer()

            if !isRegistered {
                Button("Register", action: onRegisterTap)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.blue)
                    .cornerRadius(8)
            } else {
                Text("Registered")
                    .font(.caption2)
                    .foregroundColor(.gray)
            }
        }
        .padding(12)
        .background(Color(red: 0.10, green: 0.12, blue: 0.16))
        .cornerRadius(14)
    }
}

struct ConsoleCardView: View {
    let console: SavedConsole
    let powerState: ConsolePowerState
    let isWaking: Bool
    let onConnect: () -> Void
    let onWake: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(red: 0.14, green: 0.22, blue: 0.36))
                        .frame(width: 52, height: 52)
                    Image(systemName: "playstation.logo")
                        .font(.title2)
                        .foregroundColor(powerState == .ready ? .green : (powerState == .standby ? .orange : Color(red: 0.35, green: 0.70, blue: 1.0)))
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(console.name)
                            .font(.headline)
                            .foregroundColor(.white)

                        Text(console.isPS5 ? "PS5" : "PS4")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.25))
                            .foregroundColor(.cyan)
                            .cornerRadius(4)

                        if powerState != .unknown {
                            Text(powerState.label)
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(powerState == .ready ? Color.green.opacity(0.25) : Color.orange.opacity(0.25))
                                .foregroundColor(powerState == .ready ? .green : .orange)
                                .cornerRadius(4)
                        }
                    }

                    Text(console.host)
                        .font(.subheadline.monospaced())
                        .foregroundColor(.gray)
                }

                Spacer()

                Menu {
                    Button(action: onWake) {
                        Label("Wakeup", systemImage: "bolt.fill")
                    }
                    Button(action: onEdit) {
                        Label("Edit", systemImage: "pencil")
                    }
                    Divider()
                    Button(role: .destructive, action: onDelete) {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundColor(.gray)
                        .padding(6)
                }
            }

            Divider().background(Color.white.opacity(0.1))

            HStack(spacing: 10) {
                Button(action: onConnect) {
                    HStack {
                        Image(systemName: "play.fill")
                        Text("Connect")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.16, green: 0.48, blue: 0.96))
                    .cornerRadius(10)
                }

                Button(action: onWake) {
                    HStack(spacing: 4) {
                        if isWaking {
                            ProgressView()
                                .tint(.orange)
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "bolt.fill")
                        }
                        Text("Wakeup")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.orange)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.orange.opacity(0.15))
                    .cornerRadius(10)
                }
                .disabled(isWaking)

                Button(action: onEdit) {
                    Image(systemName: "pencil")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(10)
                        .background(Color.white.opacity(0.1))
                        .cornerRadius(10)
                }
            }
        }
        .padding(14)
        .background(Color(red: 0.11, green: 0.13, blue: 0.17))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

struct AddConsoleSheet: View {
    @Environment(\.dismiss) private var dismiss
    let initialName: String
    let initialHost: String
    let initialIsPS5: Bool
    let onRegistered: (SavedConsole) -> Void

    @State private var name: String
    @State private var host: String
    @State private var accountID = ""
    @State private var pin = ""
    @State private var isPS5: Bool
    @State private var isRegistering = false
    @State private var errorMessage: String?

    init(initialName: String = "PlayStation 5", initialHost: String = "", initialIsPS5: Bool = true, onRegistered: @escaping (SavedConsole) -> Void) {
        self.initialName = initialName
        self.initialHost = initialHost
        self.initialIsPS5 = initialIsPS5
        self.onRegistered = onRegistered
        _name = State(initialValue: initialName)
        _host = State(initialValue: initialHost)
        _isPS5 = State(initialValue: initialIsPS5)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Console")) {
                    TextField("Console Name", text: $name)
                    TextField("Host (e.g. 192.168.1.5)", text: $host)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("PlayStation 5", isOn: $isPS5)
                }

                Section(
                    header: Text("Register Console"),
                    footer: Text("On the PS5, navigate to Settings -> System -> Remote Play -> Link Device to obtain the PIN.")
                ) {
                    TextField("PSN Account ID (8 bytes, base64)", text: $accountID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("PIN (8 digits)", text: $pin)
                        .keyboardType(.numberPad)
                }

                if let error = errorMessage {
                    Section {
                        Text(error)
                            .foregroundColor(.red)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Register Console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isRegistering {
                        ProgressView()
                    } else {
                        Button("Register") { registerConsole() }
                            .disabled(host.isEmpty || accountID.isEmpty || pin.count != 8)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func registerConsole() {
        isRegistering = true
        errorMessage = nil
        Task {
            do {
                let console = try await Registrar.register(
                    name: name,
                    host: host,
                    psnAccountIDBase64: accountID,
                    pin: pin,
                    isPS5: isPS5
                )
                onRegistered(console)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isRegistering = false
        }
    }
}

struct EditConsoleSheet: View {
    @Environment(\.dismiss) private var dismiss
    let console: SavedConsole
    var discoveredHosts: [String] = []
    let onSave: (String, String, Bool) -> Void

    @State private var name: String
    @State private var host: String
    @State private var isPS5: Bool

    init(console: SavedConsole, discoveredHosts: [String] = [], onSave: @escaping (String, String, Bool) -> Void) {
        self.console = console
        self.discoveredHosts = discoveredHosts
        self.onSave = onSave
        _name = State(initialValue: console.name)
        _host = State(initialValue: console.host)
        _isPS5 = State(initialValue: console.isPS5)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Manual Console Entry")) {
                    TextField("Name", text: $name)
                    TextField("Host / IP", text: $host)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("PlayStation 5", isOn: $isPS5)
                }

                if !discoveredHosts.isEmpty {
                    Section(header: Text("Quick Select Discovered IP")) {
                        ForEach(discoveredHosts, id: \.self) { ip in
                            Button(ip) { host = ip }
                        }
                    }
                }

                Section(
                    header: Text("Registered Console"),
                    footer: Text("Registration keys are preserved when updating the Host/IP address.")
                ) {
                    HStack {
                        Text("Regist Key")
                        Spacer()
                        Text(console.registKey)
                            .font(.footnote.monospaced())
                            .foregroundColor(.gray)
                    }
                }
            }
            .navigationTitle("Edit Console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(name, host, isPS5)
                        dismiss()
                    }
                    .disabled(host.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct StreamSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var settings: StreamSettings

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Stream")) {
                    Picker("Resolution", selection: $settings.resolutionHeight) {
                        Text("1080p").tag(1080)
                        Text("720p").tag(720)
                        Text("540p").tag(540)
                        Text("360p").tag(360)
                    }
                    .onChange(of: settings.resolutionHeight) { _, newHeight in
                        switch newHeight {
                        case 1080: settings.resolutionWidth = 1920
                        case 720: settings.resolutionWidth = 1280
                        case 540: settings.resolutionWidth = 960
                        default: settings.resolutionWidth = 640
                        }
                    }

                    Picker("FPS", selection: $settings.fps) {
                        Text("60").tag(60)
                        Text("30").tag(30)
                    }

                    VStack(alignment: .leading) {
                        Text("Bitrate: \(settings.bitrate) kbps")
                        Slider(
                            value: Binding(
                                get: { Double(settings.bitrate) },
                                set: { settings.bitrate = Int($0) }
                            ),
                            in: 2000...30000,
                            step: 1000
                        )
                    }
                }

                Section(header: Text("Controls & Haptics")) {
                    Toggle("On-Screen Controls", isOn: $settings.onScreenControlsEnabled)
                    Toggle("Full-Screen Touchpad Only", isOn: $settings.touchpadOnlyEnabled)
                    Toggle("Show PS Button", isOn: $settings.psButtonVisible)
                    Toggle("Rumble", isOn: $settings.rumbleEnabled)
                    Toggle("Touch Haptics", isOn: $settings.buttonHapticEnabled)
                    Toggle("Swap Cross/Moon and Box/Pyramid", isOn: $settings.swapCrossMoon)
                }

                Section(header: Text("General")) {
                    Toggle("Discover Consoles Automatically", isOn: $settings.discoveryEnabled)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
