import 'package:flutter/material.dart';

import '../services/engagement.dart';
import '../tools/tools_registry.dart';

/// A card on Home for new people: three tools that give a result in two taps.
/// It disappears once the person has made a result, or when they close it.
class QuickStartCard extends StatefulWidget {
  const QuickStartCard({super.key});

  @override
  State<QuickStartCard> createState() => _QuickStartCardState();
}

class _QuickStartCardState extends State<QuickStartCard> {
  bool _hidden = true;

  static const _picks = [
    ('convert_images', 'Convert images', Icons.transform),
    ('merge_pdf', 'Merge PDFs', Icons.merge_type),
    ('qr_scanner', 'Scan QR', Icons.qr_code_scanner),
  ];

  @override
  void initState() {
    super.initState();
    Engagement.quickStartHidden().then((v) {
      if (mounted) setState(() => _hidden = v);
    });
  }

  void _open(String id) {
    final matches = allTools.where((t) => t.id == id);
    if (matches.isEmpty) return;
    final run = matches.first.run;
    if (run != null) run(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Try a tool',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(color: scheme.onPrimaryContainer),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: Icon(Icons.close, size: 20, color: scheme.onPrimaryContainer),
                  onPressed: () {
                    Engagement.hideQuickStart();
                    setState(() => _hidden = true);
                  },
                ),
              ],
            ),
            Text(
              'Get a result in two taps.',
              style: TextStyle(color: scheme.onPrimaryContainer.withValues(alpha: 0.8)),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in _picks)
                  ActionChip(
                    avatar: Icon(p.$3, size: 18),
                    label: Text(p.$2),
                    onPressed: () => _open(p.$1),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
