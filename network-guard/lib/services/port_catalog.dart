import '../models/finding.dart';

/// What an open TCP port means, and how risky it is.
class PortInfo {
  const PortInfo(
    this.port,
    this.name, {
    this.onRouter = Severity.ok,
    this.onDevice = Severity.ok,
    this.why,
  });

  final int port;
  final String name;

  /// Risk when the router itself has this port open.
  final Severity onRouter;

  /// Risk when another device on the network has it open.
  final Severity onDevice;

  /// Plain-language explanation shown when the port is risky.
  final String? why;
}

class PortCatalog {
  PortCatalog._();

  static const List<PortInfo> all = [
    PortInfo(21, 'FTP file server',
        onRouter: Severity.warning,
        onDevice: Severity.info,
        why: 'FTP sends passwords unencrypted. On routers it is usually '
            'USB-drive sharing that you can turn off if unused.'),
    PortInfo(22, 'SSH remote login',
        onRouter: Severity.info,
        onDevice: Severity.info,
        why: 'Remote command-line login. Fine if you set it up, otherwise '
            'it should be off.'),
    PortInfo(23, 'Telnet remote login',
        onRouter: Severity.danger,
        onDevice: Severity.warning,
        why: 'Telnet is an old, unencrypted remote login. Botnets such as '
            'Mirai break into routers and cameras through it, usually with '
            'factory passwords.'),
    PortInfo(53, 'DNS server',
        onDevice: Severity.info,
        why: 'This device answers DNS lookups. Normal for the router or a '
            'Pi-hole; unexpected on anything else.'),
    PortInfo(80, 'Web page (HTTP)',
        onRouter: Severity.info,
        why: 'The router settings page is served without encryption. Make '
            'sure it uses a strong, non-default password.'),
    PortInfo(135, 'Windows RPC'),
    PortInfo(139, 'Windows file sharing (NetBIOS)'),
    PortInfo(443, 'Secure web page (HTTPS)'),
    PortInfo(445, 'Windows file sharing (SMB)',
        onRouter: Severity.warning,
        onDevice: Severity.info,
        why: 'File sharing is switched on. On routers this is usually a '
            'USB drive; make sure it needs a password.'),
    PortInfo(515, 'Printer (LPD)'),
    PortInfo(548, 'Apple file sharing'),
    PortInfo(554, 'Video stream (RTSP)',
        onRouter: Severity.info,
        onDevice: Severity.info,
        why: 'Typical for security cameras. Make sure the camera has its '
            'own strong password and up-to-date firmware.'),
    PortInfo(631, 'Printer (IPP)'),
    PortInfo(1723, 'PPTP VPN',
        onRouter: Severity.warning,
        onDevice: Severity.info,
        why: 'PPTP is an obsolete VPN with broken encryption. Use WireGuard '
            'or OpenVPN instead, or turn it off.'),
    PortInfo(1883, 'MQTT (smart home)',
        onDevice: Severity.info,
        onRouter: Severity.warning,
        why: 'Unencrypted smart-home messaging. Make sure it requires a '
            'password.'),
    PortInfo(3389, 'Windows Remote Desktop',
        onRouter: Severity.danger,
        onDevice: Severity.warning,
        why: 'Remote Desktop is a common way in for ransomware gangs. Keep '
            'it off unless you use it, and never expose it to the internet.'),
    PortInfo(4444, 'Backdoor / hacking-tool port',
        onRouter: Severity.danger,
        onDevice: Severity.danger,
        why: 'Port 4444 is the default for hacking tools such as Metasploit '
            'and several backdoors. It is rarely used by legitimate home '
            'software.'),
    PortInfo(5000, 'UPnP / web service',
        onRouter: Severity.info,
        why: 'Often the router\'s UPnP control service, which lets devices '
            'open ports automatically.'),
    PortInfo(5555, 'Android debugging (ADB)',
        onRouter: Severity.danger,
        onDevice: Severity.danger,
        why: 'Android Debug Bridge is open to the network. Anyone on your '
            'Wi-Fi can install apps and take full control. Cheap Android TV '
            'boxes ship like this and botnets (ADB.Miner) exploit it.'),
    PortInfo(5900, 'Screen sharing (VNC)',
        onRouter: Severity.danger,
        onDevice: Severity.warning,
        why: 'Remote screen control. Make sure it has a strong password, or '
            'turn it off.'),
    PortInfo(6667, 'IRC chat (botnet channel)',
        onRouter: Severity.danger,
        onDevice: Severity.danger,
        why: 'IRC servers are almost never run at home but are a classic '
            'botnet command channel.'),
    PortInfo(7000, 'AirPlay'),
    PortInfo(7547, 'ISP remote management (TR-069)',
        onRouter: Severity.warning,
        onDevice: Severity.warning,
        why: 'Lets your internet provider manage the router. Normal on ISP '
            'routers, but it was hacked at scale in 2016. Keep firmware '
            'updated; it should never be on a non-router device.'),
    PortInfo(8008, 'Chromecast / web'),
    PortInfo(8009, 'Chromecast'),
    PortInfo(8080, 'Alternate web admin',
        onRouter: Severity.warning,
        onDevice: Severity.info,
        why: 'A second admin page, often used for remote management. Turn '
            'off remote/WAN administration unless you need it.'),
    PortInfo(8081, 'Alternate web admin',
        onRouter: Severity.warning,
        why: 'A second admin page, often used for remote management.'),
    PortInfo(8291, 'MikroTik Winbox',
        onRouter: Severity.warning,
        why: 'MikroTik management port, exploited by VPNFilter and '
            'Chimay-Red on unpatched routers. Keep RouterOS updated.'),
    PortInfo(8443, 'Alternate secure admin',
        onRouter: Severity.warning,
        onDevice: Severity.info,
        why: 'A second admin page, often used for remote management.'),
    PortInfo(8888, 'Alternate web admin',
        onRouter: Severity.warning,
        why: 'A second admin page, often used for remote management.'),
    PortInfo(9100, 'Printer (raw)'),
    PortInfo(31337, 'Classic backdoor port',
        onRouter: Severity.danger,
        onDevice: Severity.danger,
        why: '"31337" ("eleet") is a port traditionally used by backdoors.'),
    PortInfo(32400, 'Plex media server'),
    PortInfo(32764, 'Known router backdoor',
        onRouter: Severity.danger,
        onDevice: Severity.danger,
        why: 'A factory backdoor found in 2014 in some Linksys, Netgear and '
            'Cisco routers. It gives full control without a password. '
            'Update the firmware or replace the router.'),
    PortInfo(37215, 'Huawei exploit port',
        onRouter: Severity.danger,
        onDevice: Severity.warning,
        why: 'Port used by a widely exploited Huawei router flaw '
            '(CVE-2017-17215, Satori/Mirai botnets).'),
    PortInfo(49000, 'Router management (TR-064)',
        onRouter: Severity.info,
        why: 'Local management interface used by FRITZ!Box and other '
            'routers.'),
    PortInfo(49152, 'UPnP service'),
    PortInfo(52869, 'Realtek UPnP exploit port',
        onRouter: Severity.danger,
        onDevice: Severity.warning,
        why: 'Port of a Realtek UPnP service with a well-known remote '
            'takeover flaw (CVE-2014-8361) abused by botnets.'),
    PortInfo(62078, 'Apple device sync'),
  ];

  static final Map<int, PortInfo> byPort = {for (final p in all) p.port: p};

  static PortInfo info(int port) =>
      byPort[port] ?? PortInfo(port, 'Port $port');

  static String name(int port) => info(port).name;

  /// Ports tried on every address to see if anything lives there. Most
  /// devices have at least one of these open, or answer "closed" quickly,
  /// which also proves they exist.
  static const discoveryPorts = [
    80, 443, 22, 445, 139, 554, 7000, 8009, 8080, 62078,
  ];

  /// Ports checked on every device that answered.
  static List<int> get deepScanPorts => [for (final p in all) p.port];

  /// Inside ports that are dangerous to forward from the internet.
  static const riskyForwardPorts = {
    21, 22, 23, 135, 139, 445, 1883, 3389, 4444, 5555, 5900, 6667, 31337,
  };
}
