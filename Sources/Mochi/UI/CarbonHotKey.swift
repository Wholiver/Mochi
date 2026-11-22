import Foundation
import Carbon

public final class CarbonHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var actionBlock: (() -> Void)?

    public init() {}

    public func registerOptionSpace(onTrigger: @escaping () -> Void) {
        self.actionBlock = onTrigger

        let hotKeyID = EventHotKeyID(signature: OSType(0x4E544348), id: 1) // 'NTCH'
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))

        let handler: EventHandlerUPP = { _, event, userData in
            guard let userData = userData else { return noErr }
            let target = Unmanaged<CarbonHotKey>.fromOpaque(userData).takeUnretainedValue()
            target.actionBlock?()
            return noErr
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, selfPtr, &eventHandler)

        // kVK_Space is 49 (0x31)
        let spaceKeyCode: UInt32 = 49
        let optionModifier: UInt32 = UInt32(optionKey)

        RegisterEventHotKey(spaceKeyCode, optionModifier, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    deinit {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandler {
            RemoveEventHandler(handler)
        }
    }
}
