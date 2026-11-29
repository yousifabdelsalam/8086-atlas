import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lens_ui/lens_ui.dart';

TextStyle tutorialText(double size, Color color, {bool bold = false}) => TextStyle(
  fontFamily: 'IBMPlexSansArabic',
  package: LensFonts.package,
  fontSize: size,
  fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
  color: color,
  height: 1.35,
);

/// Keeps English controls and keyboard shortcuts together in the RTL guide.
String tutorialCopy(String text) =>
    text.replaceAllMapped(RegExp(r'\{([^}]+)\}'), (match) => '\u2066${match[1]!.replaceAll(' ', '\u00a0')}\u2069');

/// This invitation is shown on both launch paths.
final class TutorialPage extends StatelessWidget {
  const TutorialPage({super.key, required this.onClose, required this.onStart});

  final VoidCallback onClose;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final p = LensTheme.of(context).palette;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): onClose},
        child: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: Center(
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.panel,
                    border: Border.all(color: p.border),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tutorialCopy('أهلًا بيك في {8086 Atlas}'), style: tutorialText(32, p.ink, bold: true)),
                        const SizedBox(height: 10),
                        Text(
                          'جرّب على مثال. هنمشي مع بعض على الأزرار واختصارات لوحة المفاتيح جوّه البرنامج.',
                          style: tutorialText(21, p.ink),
                        ),
                        const SizedBox(height: 6),
                        Text('التجربة ليها نسخة خاصة، وملفاتك وإعداداتك هتفضل زي ما هي.', style: tutorialText(18, p.muted)),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: p.code, foregroundColor: Colors.white),
                              onPressed: onStart,
                              child: Text('ابدأ التدريب', style: tutorialText(19, Colors.white, bold: true)),
                            ),
                            TextButton(
                              autofocus: true,
                              onPressed: onClose,
                              child: Text('تخطي', style: tutorialText(19, p.ink, bold: true)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
