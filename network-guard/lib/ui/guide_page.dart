import 'package:material_ui/material_ui.dart';

import 'common.dart';

class GuidePage extends StatelessWidget {
  const GuidePage({super.key});

  static const checklist = [
    (
      'admin-password',
      'Change the router\'s admin password',
      'This is the password for the router\'s settings page, not the Wi-Fi '
          'password. Factory passwords (often on a sticker) are the #1 way '
          'routers get taken over.'
    ),
    (
      'firmware',
      'Update the router\'s firmware',
      'Look for "Firmware update" in the settings page or the maker\'s app, '
          'and turn on automatic updates. If your router no longer receives '
          'updates, replace it.'
    ),
    (
      'wifi-security',
      'Use WPA3 or WPA2 (AES) with a long Wi-Fi password',
      'Avoid WEP, WPA or "TKIP". Use at least 12 characters that aren\'t '
          'easy to guess.'
    ),
    (
      'wps',
      'Turn off WPS',
      'The 8-digit WPS PIN can be cracked in hours on many routers.'
    ),
    (
      'remote-admin',
      'Turn off remote management',
      'Also called "Remote access", "Web access from WAN" or "Cloud '
          'management". Nobody outside your home should be able to reach '
          'the settings page.'
    ),
    (
      'upnp',
      'Turn off UPnP unless you need it',
      'Game consoles sometimes need it. If you keep it, check the Router tab '
          'now and then to see which ports it has opened.'
    ),
    (
      'dns',
      'Check the router\'s DNS servers',
      'They should be automatic (your provider) or a service you chose, such '
          'as 1.1.1.1, 8.8.8.8 or 9.9.9.9. Strange DNS servers are a classic '
          'sign of a hacked router.'
    ),
    (
      'guest',
      'Put smart gadgets on a guest network',
      'Cameras, plugs, bulbs and TVs are the least secure devices. A separate '
          'guest or "IoT" network keeps them away from your computers and '
          'phones.'
    ),
    (
      'device-list',
      'Look at the router\'s connected-devices list',
      'It shows every device\'s hardware (MAC) address and often its maker, '
          'which phones are not allowed to read. Compare it with this app.'
    ),
  ];

  static const hackedSteps = [
    (
      'Cut the connection if things look actively wrong',
      'Unplug the cable between your modem and router (or the router\'s '
          'internet cable). Your devices stay on Wi-Fi but the attacker loses '
          'access.'
    ),
    (
      'Log in to the router from a trusted device',
      'Use a computer on a cable if you can. Change the admin password '
          'first.'
    ),
    (
      'Look for changes you didn\'t make',
      'DNS servers, port forwarding, remote management, extra user accounts, '
          'VPN settings, and the connected-devices list. Remove anything you '
          'don\'t recognize.'
    ),
    (
      'If in doubt, factory-reset the router',
      'Hold the reset button for about 10 seconds, then set it up again with '
          'new passwords and update the firmware straight away.'
    ),
    (
      'Change the Wi-Fi password',
      'Every device has to reconnect with the new password, which kicks out '
          'anyone who shouldn\'t be there.'
    ),
    (
      'Change your important passwords',
      'From a trusted device, change email and banking passwords and turn on '
          'two-step verification.'
    ),
    (
      'Call your internet provider',
      'Especially if they supplied the router, or the problem comes back.'
    ),
  ];

  static const limits = [
    'Phones aren\'t allowed to read hardware (MAC) addresses, so devices are '
        'recognized by name or address. A device can look "new" after it gets '
        'a different address.',
    'Devices that are asleep or block all connections (many phones and '
        'laptops) may not show up on every scan.',
    'The app checks your network from the inside. It can\'t read the '
        'router\'s own logs or see attacks from the internet that the router '
        'blocks.',
    'A clean result is good news, not a guarantee. Combine it with the '
        'checklist above.',
    'Only scan networks you own or have permission to test.',
  ];

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final done = checklist.where((c) => state.checklist[c.$1] ?? false).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Guide')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          SectionHeader('Lock down your router',
              subtitle: '$done of ${checklist.length} done. Tick items off as '
                  'you go through your router\'s settings.'),
          Card(
            child: Column(
              children: [
                for (final (id, title, body) in checklist)
                  CheckboxListTile(
                    value: state.checklist[id] ?? false,
                    onChanged: (v) => state.setChecklist(id, v ?? false),
                    title: Text(title),
                    subtitle: Text(body),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
              ],
            ),
          ),
          const SectionHeader('Think you\'ve been hacked?',
              subtitle: 'Do these in order.'),
          Card(
            child: Column(
              children: [
                for (final (i, (title, body)) in hackedSteps.indexed)
                  ListTile(
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: scheme.errorContainer,
                      child: Text('${i + 1}',
                          style: text.labelLarge
                              ?.copyWith(color: scheme.onErrorContainer)),
                    ),
                    title: Text(title),
                    subtitle: Text(body),
                  ),
              ],
            ),
          ),
          const SectionHeader('What this app can and can\'t see'),
          for (final line in limits)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(Icons.info_outline,
                        size: 18, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(line, style: text.bodyMedium)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
