import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small on-device counters for the welcome screen, the "Try a tool" card and
/// the one-time rating prompt. Nothing here leaves the phone.
class Engagement {
  Engagement._();

  static const playLink = 'https://play.google.com/store/apps/details?id=com.aos.polo';
  static const feedbackEmail = 'ashwithfrank.dev@gmail.com';

  static const _welcomeKey = 'welcome_done';
  static const _quickKey = 'quick_start_hidden';
  static const _successKey = 'success_count';
  static const _daysKey = 'success_days';
  static const _askedKey = 'review_asked_ms';

  // Ask only after this many finished tool actions on this many different days.
  static const _minSuccesses = 5;
  static const _minDays = 2;
  static const _gap = Duration(days: 60);

  static bool _asking = false;

  static Future<bool> welcomeDone() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_welcomeKey) ?? false;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setWelcomeDone() async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_welcomeKey, true);
    } catch (_) {}
  }

  static Future<bool> quickStartHidden() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_quickKey) ?? false;
    } catch (_) {
      return true;
    }
  }

  static Future<void> hideQuickStart() async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_quickKey, true);
    } catch (_) {}
  }

  /// Call when a tool has finished and saved a result.
  static Future<void> noteSuccess() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final count = (prefs.getInt(_successKey) ?? 0) + 1;
      await prefs.setInt(_successKey, count);
      // A person who has made a result no longer needs the "Try a tool" card.
      await prefs.setBool(_quickKey, true);

      final now = DateTime.now();
      final today = '${now.year}-${now.month}-${now.day}';
      final days = prefs.getStringList(_daysKey) ?? <String>[];
      if (!days.contains(today)) {
        days.add(today);
        await prefs.setStringList(_daysKey, days);
      }

      if (count < _minSuccesses || days.length < _minDays || _asking) return;
      final asked = prefs.getInt(_askedKey);
      if (asked != null &&
          now.difference(DateTime.fromMillisecondsSinceEpoch(asked)) < _gap) {
        return;
      }
      _asking = true;
      await prefs.setInt(_askedKey, now.millisecondsSinceEpoch);
      // Let the person see their result first.
      await Future<void>.delayed(const Duration(seconds: 2));
      final review = InAppReview.instance;
      if (await review.isAvailable()) await review.requestReview();
    } catch (_) {
      // Never let this get in the way of a finished tool.
    } finally {
      _asking = false;
    }
  }

  /// Opens Polo's page on Google Play (the "Rate Polo" row in Settings).
  static Future<void> openStoreListing() async {
    await InAppReview.instance.openStoreListing();
  }
}
