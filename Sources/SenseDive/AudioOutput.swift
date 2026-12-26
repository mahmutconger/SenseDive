import CoreAudio

/// Where the sound goes, as far as the system tells. Reads device properties only
/// and never opens the microphone.
enum AudioOutput {
    case headphones, speakers, unknown

    static var current: AudioOutput {
        guard let device = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice),
              device != kAudioObjectUnknown else { return .unknown }
        switch read(device, kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput) {
        case 0x6864_706E: return .headphones // 'hdpn'
        case 0x6973_706B: return .speakers // 'ispk'
        default: break
        }
        switch read(device, kAudioDevicePropertyTransportType) {
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeAirPlay:
            return .speakers
        // Bluetooth and USB devices can be either.
        default: return .unknown
        }
    }

    private static func read(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }
}
