import CoreAudio
import Foundation

/// Read only public HAL properties. Names and persistent hardware UIDs never enter a note.
struct AudioInput: Sendable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let transport: UInt32

    var isMacBookMicrophone: Bool {
        transport == kAudioDeviceTransportTypeBuiltIn && name.localizedCaseInsensitiveContains("MacBook")
    }

    static var systemDefault: AudioInput? {
        let id = number(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice)
        return id.flatMap(describe)
    }

    static func describe(_ id: AudioDeviceID) -> AudioInput? {
        guard id != kAudioObjectUnknown, let name = string(id, kAudioObjectPropertyName),
              let uid = string(id, kAudioDevicePropertyDeviceUID), !uid.isEmpty else { return nil }
        return AudioInput(id: id, uid: uid, name: name, transport: number(id, kAudioDevicePropertyTransportType) ?? 0)
    }

    static func available() -> [AudioInput] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = property(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let stride = MemoryLayout<AudioDeviceID>.stride
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr,
              size > 0, Int(size) % stride == 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / stride)
        guard ids.withUnsafeMutableBytes({ bytes in
            AudioObjectGetPropertyData(system, &address, 0, nil, &size, bytes.baseAddress!)
        }) == noErr else { return [] }
        return ids.compactMap { id in
            var streams = property(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeInput)
            var bytes: UInt32 = 0
            guard number(id, kAudioDevicePropertyDeviceIsAlive) == 1,
                  AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0 else { return nil }
            return describe(id)
        }
    }

    private static func property(_ selector: AudioObjectPropertySelector,
                                 scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func number(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = property(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = property(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr,
              let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
