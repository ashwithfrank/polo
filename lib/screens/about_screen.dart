import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../widgets/haptics.dart';
import '../widgets/polo_message.dart';
import 'polo_run_screen.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  static const _repoUrl = 'https://github.com/ashwithfrank/polo';

  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  // A hidden extra: tap the icon seven times.
  int _taps = 0;
  DateTime _lastTap = DateTime(2000);

  void _iconTapped() {
    final now = DateTime.now();
    _taps = now.difference(_lastTap) > const Duration(seconds: 2) ? 1 : _taps + 1;
    _lastTap = now;
    if (_taps >= 7) {
      _taps = 0;
      Haptics.strong();
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PoloRunScreen()));
    } else if (_taps >= 4) {
      showPoloMessage(context, '${7 - _taps} more…');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: FutureBuilder<PackageInfo>(
        future: _info,
        builder: (context, snapshot) {
          final info = snapshot.data;
          final version = info == null
              ? ''
              : 'Version ${info.version} (${info.buildNumber})';

          return ListView(
            children: [
              const SizedBox(height: 32),
              Center(
                child: GestureDetector(
                  onTap: _iconTapped,
                  child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Image.asset(
                    'assets/icon/icon.png',
                    width: 88,
                    height: 88,
                    errorBuilder: (_, _, _) => Container(
                      width: 88,
                      height: 88,
                      color: scheme.primaryContainer,
                      child: Icon(Icons.folder_rounded, size: 44, color: scheme.primary),
                    ),
                  ),
                ),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  'Polo',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: Text(
                  version,
                  style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.6)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 16, 32, 24),
                child: Text(
                  'A fast, clean file manager for Android with built-in tools.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.8)),
                ),
              ),
              const Divider(height: 1),
              const ListTile(
                leading: Icon(Icons.person_outline),
                title: Text('Developed by'),
                subtitle: Text('Ashwith Frank'),
              ),
              const ListTile(
                leading: Icon(Icons.code),
                title: Text('Powered by'),
                subtitle: Text('AlphaOmega Studio'),
              ),
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('Package'),
                subtitle: Text(info?.packageName ?? 'com.aos.polo'),
              ),
              ListTile(
                leading: const Icon(Icons.link),
                title: const Text('Source code'),
                subtitle: const Text('github.com/ashwithfrank/polo'),
                onTap: () async {
                  await Clipboard.setData(const ClipboardData(text: _repoUrl));
                  if (!context.mounted) return;
                  showPoloMessage(context, 'Link copied');
                },
              ),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('Open source licenses'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Polo',
                  applicationVersion: info?.version,
                  applicationLegalese: '© 2026 Ashwith Frank, AlphaOmega Studio',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}