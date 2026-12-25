import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/file_service.dart';
import '../services/output_location.dart';
import '../services/settings_controller.dart';
import '../theme/theme_controller.dart';
import '../widgets/accent_picker.dart';
import '../widgets/cockpit.dart';
import 'about_screen.dart';
import 'customize_home_screen.dart';
import 'trash_screen.dart';
import '../widgets/haptics.dart';
import '../services/engagement.dart';
import '../widgets/polo_message.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.themeController,
    required this.settings,
  });

  final ThemeController themeController;
  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge([themeController, settings]),
        builder: (context, _) {
          final scheme = Theme.of(context).colorScheme;
          return ListView(
            padding: const EdgeInsets.only(top: 4, bottom: 24),
            children: [
              CockpitPanel(
                index: 0,
                title: 'Appearance',
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.brightness_auto_outlined),
                          label: Text('System'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_outlined),
                          label: Text('Light'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode_outlined),
                          label: Text('Dark'),
                        ),
                      ],
                      selected: {themeController.mode},
                      onSelectionChanged: (s) => themeController.setMode(s.first),
                    ),
                  ),
                  SwitchRow(
                    title: 'True black',
                    subtitle: 'A pure black dark theme. Saves battery on OLED screens',
                    value: themeController.oled,
                    onChanged: themeController.setOled,
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Text('Accent colour'),
                  ),
                  AccentPicker(controller: themeController),
                  const SizedBox(height: 8),
                ],
              ),
              CockpitPanel(
                index: 1,
                title: 'Home',
                children: [
                  ListTile(
                    leading: const Icon(Icons.dashboard_customize_outlined),
                    title: const Text('Customize Home'),
                    subtitle: const Text('Hide or reorder blocks and pick quick access folders'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => CustomizeHomeScreen(settings: settings)),
                    ),
                  ),
                ],
              ),
              CockpitPanel(
                index: 2,
                title: 'Browsing',
                children: [
                  SwitchRow(
                    title: 'Show hidden files',
                    subtitle: 'Files and folders that start with a dot',
                    value: settings.showHidden,
                    onChanged: settings.setShowHidden,
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Text('Sort files by'),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: SegmentedButton<SortBy>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: SortBy.name, label: Text('Name')),
                        ButtonSegment(value: SortBy.date, label: Text('Date')),
                        ButtonSegment(value: SortBy.size, label: Text('Size')),
                      ],
                      selected: {settings.sortBy},
                      onSelectionChanged: (s) => settings.setSortBy(s.first),
                    ),
                  ),
                ],
              ),
              CockpitPanel(
                index: 3,
                title: 'Saving results',
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 6, 16, 4),
                    child: Text('Where tools save what they make'),
                  ),
                  for (final o in const [
                    (OutputMode.smart, 'Smart (recommended)',
                    'Edits stay next to the original. Scans, QR codes and other new things go to the Polo folder'),
                    (OutputMode.nextToOriginal, 'Next to the original',
                    'Scans and QR codes still go to the Polo folder'),
                    (OutputMode.poloFolder, 'Always the Polo folder',
                    'Polo/Images, Documents, Scans, QR codes, Archives'),
                  ])
                    LightChoiceRow(
                      selected: settings.outputMode == o.$1,
                      title: o.$2,
                      subtitle: o.$3,
                      onTap: () => settings.setOutputMode(o.$1),
                    ),
                ],
              ),
              CockpitPanel(
                index: 4,
                title: 'Selecting files',
                children: [
                  SwitchRow(
                    title: 'Slide to select',
                    subtitle: 'Hold a file, then slide up or down to select more',
                    value: settings.dragSelect,
                    onChanged: settings.setDragSelect,
                  ),
                  ListTile(
                    title: const Text('Hold time'),
                    subtitle: Text('${settings.longPressMs} ms. Shorter selects faster'),
                  ),
                  Slider(
                    min: 250,
                    max: 1000,
                    divisions: 15,
                    label: '${settings.longPressMs} ms',
                    value: settings.longPressMs.toDouble().clamp(250, 1000),
                    onChanged: (v) => settings.setLongPressMs(v.round()),
                  ),
                ],
              ),
              CockpitPanel(
                index: 5,
                title: 'Feel',
                children: [
                  SwitchRow(
                    title: 'Vibration',
                    subtitle: 'A small buzz when you select or switch tabs',
                    value: settings.haptics,
                    onChanged: settings.setHaptics,
                  ),
                  if (settings.haptics)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 1, label: Text('Light')),
                          ButtonSegment(value: 2, label: Text('Medium')),
                          ButtonSegment(value: 3, label: Text('Strong')),
                        ],
                        selected: {settings.hapticStrength},
                        onSelectionChanged: (v) {
                          settings.setHapticStrength(v.first);
                          Haptics.test();
                        },
                      ),
                    ),
                  SwitchRow(
                    title: 'Animations',
                    subtitle: 'Fades, slides and press effects',
                    value: settings.animations,
                    onChanged: settings.setAnimations,
                  ),
                ],
              ),
              CockpitPanel(
                index: 6,
                title: 'Files',
                children: [
                  ListTile(
                    leading: const Icon(Icons.delete_outline),
                    title: const Text('Trash'),
                    subtitle: const Text('Restore deleted files'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const TrashScreen()),
                    ),
                  ),
                ],
              ),
              CockpitPanel(
                index: 7,
                title: 'Help and support',
                children: [
                  ListTile(
                    leading: const Icon(Icons.share_outlined),
                    title: const Text('Share Polo'),
                    subtitle: const Text('Tell a friend about it'),
                    onTap: () => SharePlus.instance.share(
                      ShareParams(
                        text:
                        'Polo is a free file manager for Android with handy tools to convert, compress, scan and protect photos, PDFs and videos. It works fully offline, with no ads.\n${Engagement.playLink}',
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.star_outline),
                    title: const Text('Rate Polo'),
                    subtitle: const Text('Leave an honest rating on Google Play'),
                    onTap: () async {
                      try {
                        await Engagement.openStoreListing();
                      } catch (_) {
                        if (context.mounted) showPoloMessage(context, "Couldn't open Google Play");
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.mail_outline),
                    title: const Text('Send feedback'),
                    subtitle: const Text('Found a problem or have an idea? Write to me'),
                    onTap: () async {
                      // Only what helps to find a problem. It is written into the email
                      // for the person to read, edit or delete before sending.
                      var details = '';
                      try {
                        final info = await PackageInfo.fromPlatform();
                        details = 'Polo ${info.version} (${info.buildNumber})\n'
                            '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
                      } catch (_) {}
                      final uri = Uri(
                        scheme: 'mailto',
                        path: Engagement.feedbackEmail,
                        // Built by hand: queryParameters would turn spaces into "+" in mail apps.
                        query: 'subject=${Uri.encodeComponent('Polo feedback')}'
                            '&body=${Uri.encodeComponent('\n\n---\nDetails to help me fix things (you can delete these lines):\n$details')}',
                      );
                      var opened = false;
                      try {
                        opened = await launchUrl(uri);
                      } catch (_) {}
                      if (!opened) {
                        await Clipboard.setData(const ClipboardData(text: Engagement.feedbackEmail));
                        if (context.mounted) {
                          showPoloMessage(context, 'Email address copied: ${Engagement.feedbackEmail}');
                        }
                      }
                    },
                  ),
                ],
              ),
              CockpitPanel(
                index: 8,
                title: 'About',
                children: [
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text('About Polo'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const AboutScreen()),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Center(
                  child: Text(
                    'ALL SYSTEMS GO',
                    style: TextStyle(
                      color: scheme.onSurface.withValues(alpha: 0.35),
                      fontSize: 11,
                      letterSpacing: 2.4,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
