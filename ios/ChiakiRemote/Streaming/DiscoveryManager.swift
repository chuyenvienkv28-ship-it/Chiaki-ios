import Foundation
import Combine

@MainActor
final class DiscoveryManager: ObservableObject {
    @Published var discoveredConsoles: [DiscoveredConsole] = []
    @Published var isDiscovering: Bool = false
    
    private var discoveryPtr: OpaquePointer?
    
    func start() {
        guard discoveryPtr == nil else { return }
        isDiscovering = true
        
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        
        let callback: ChiakiShimDiscoveryCallback = { hostPtr, namePtr, idPtr, stateRaw, isPS5, user in
            guard let hostPtr = hostPtr, let user = user else { return }
            let manager = Unmanaged<DiscoveryManager>.fromOpaque(user).takeUnretainedValue()
            let host = String(cString: hostPtr)
            let name = namePtr != nil ? String(cString: namePtr!) : "PlayStation"
            let hostId = idPtr != nil ? String(cString: idPtr!) : ""
            let state = ConsolePowerState(rawValue: Int(stateRaw)) ?? .unknown
            
            Task { @MainActor in
                let item = DiscoveredConsole(
                    host: host,
                    name: name,
                    hostId: hostId,
                    state: state,
                    isPS5: isPS5
                )
                if let idx = manager.discoveredConsoles.firstIndex(where: { $0.host == host }) {
                    manager.discoveredConsoles[idx] = item
                } else {
                    manager.discoveredConsoles.append(item)
                }
            }
        }
        
        discoveryPtr = chiaki_shim_discovery_start(callback, selfPtr)
    }
    
    func stop() {
        if let ptr = discoveryPtr {
            chiaki_shim_discovery_stop(ptr)
            discoveryPtr = nil
        }
        isDiscovering = false
        discoveredConsoles.removeAll()
    }
}
