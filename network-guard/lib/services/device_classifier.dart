import '../models/device.dart';

/// Guesses what kind of device something is from its name and open ports.
/// This is a best guess to help the user recognize devices, not proof.
class DeviceClassifier {
  DeviceClassifier._();

  static DeviceType classify({
    required Iterable<int> ports,
    String? name,
    bool isGateway = false,
    bool isSelf = false,
  }) {
    if (isSelf) return DeviceType.thisDevice;
    if (isGateway) return DeviceType.router;

    final n = (name ?? '').toLowerCase();
    bool has(List<String> words) => words.any(n.contains);
    final p = ports.toSet();

    // Names are the strongest signal.
    if (has(['iphone', 'ipad', 'android', 'galaxy', 'pixel', 'oneplus',
        'xiaomi', 'redmi', 'huawei-', 'oppo', 'motorola', 'moto-'])) {
      return DeviceType.phone;
    }
    if (has(['xbox', 'playstation', 'ps4', 'ps5', 'nintendo', 'switch'])) {
      return DeviceType.console;
    }
    if (has(['printer', 'epson', 'brother', 'canon', 'officejet', 'laserjet',
        'deskjet'])) {
      return DeviceType.printer;
    }
    if (has(['cam', 'hikvision', 'dahua', 'reolink', 'arlo', 'wyze', 'ring-',
        'doorbell', 'blink', 'eufy'])) {
      return DeviceType.camera;
    }
    if (has(['tv', 'roku', 'firestick', 'fire-tv', 'chromecast', 'bravia',
        'appletv', 'apple-tv', 'shield'])) {
      return DeviceType.tv;
    }
    if (has(['sonos', 'echo', 'alexa', 'homepod', 'google-home', 'nest-mini',
        'nest-audio', 'speaker'])) {
      return DeviceType.speaker;
    }
    if (has(['nas', 'synology', 'diskstation', 'qnap', 'truenas'])) {
      return DeviceType.storage;
    }
    if (has(['esp', 'tasmota', 'shelly', 'tuya', 'sonoff', 'hue', 'nest',
        'ecobee', 'smartthings', 'wemo', 'kasa', 'plug', 'bulb', 'thermostat',
        'homeassistant', 'home-assistant', 'roborock', 'roomba'])) {
      return DeviceType.smartHome;
    }
    if (has(['macbook', 'imac', 'mac-mini', 'macmini', 'macpro', 'desktop-',
        'laptop', 'pc-', '-pc', 'thinkpad', 'surface', 'ubuntu', 'raspberrypi'])) {
      return DeviceType.computer;
    }

    // Then fall back to the services the device offers.
    if (p.contains(62078)) return DeviceType.appleDevice;
    if (p.contains(5555)) return DeviceType.tv; // Android TV boxes
    if (p.contains(8008) || p.contains(8009)) return DeviceType.tv;
    if (p.contains(9100) || p.contains(631) || p.contains(515)) {
      return DeviceType.printer;
    }
    if (p.contains(554)) return DeviceType.camera;
    if (p.contains(3389) || p.contains(135)) return DeviceType.computer;
    if (p.contains(445) && p.contains(80) && p.contains(443)) {
      return DeviceType.storage;
    }
    if (p.contains(445) || p.contains(139) || p.contains(548) ||
        p.contains(22)) {
      return DeviceType.computer;
    }
    if (p.contains(7000)) return DeviceType.appleDevice;
    if (p.contains(1883)) return DeviceType.smartHome;
    return DeviceType.unknown;
  }
}
