import 'package:flutter/material.dart';

import '../services/engagement.dart';

/// Shows the welcome page once, on the very first launch, then the app.
class FirstRunGate extends StatefulWidget {
  const FirstRunGate({super.key, required this.child});

  final Widget child;

  @override
  State<FirstRunGate> createState() => _FirstRunGateState();
}

class _FirstRunGateState extends State<FirstRunGate> {
  bool? _done;

  @override
  void initState() {
    super.initState();
    Engagement.welcomeDone().then((v) {
      if (mounted) setState(() => _done = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final done = _done;
    if (done == null) return const Scaffold(body: SizedBox.shrink());
    if (done) return widget.child;
    return WelcomeScreen(
      onStart: () {
        Engagement.setWelcomeDone();
        setState(() => _done = true);
      },
    );
  }
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    Widget point(IconData icon, String title, String body) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: scheme.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleSmall),
                    const SizedBox(height: 2),
                    Text(body, style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.7))),
                  ],
                ),
              ),
            ],
          ),
        );

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ListView(
                  children: [
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset('assets/icon/icon.png', width: 72, height: 72),
                    ),
                    const SizedBox(height: 20),
                    Text('Welcome to Polo', style: text.headlineSmall),
                    const SizedBox(height: 6),
                    Text(
                      'One app for your files and the tools you usually need.',
                      style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.7)),
                    ),
                    const SizedBox(height: 32),
                    point(Icons.folder_outlined, 'Manage your files',
                        'Browse, search, copy, move, share and keep favourites.'),
                    point(Icons.build_circle_outlined, 'Tools for everyday jobs',
                        'Convert and compress photos, PDFs and videos. Scan documents and QR codes. Read text from pictures.'),
                    point(Icons.lock_outline, 'Private and offline',
                        'Everything happens on your phone. No account, no ads, no internet needed.'),
                  ],
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: onStart,
                child: const Text('Get started'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
