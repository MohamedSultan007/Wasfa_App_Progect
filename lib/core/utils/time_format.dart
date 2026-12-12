import 'package:material_ui/material_ui.dart' show TimeOfDay;

/// Display-only conversion. Occurrence keys and saved schedules retain HH:mm.
abstract final class ClockDisplay {
  static final _clock = RegExp(
    r'(?<![\d:])([01]?[0-9]|2[0-3]):([0-5][0-9])(?:\s*(AM(?![A-Za-z])|PM(?![A-Za-z])|صباح(?:اً|ًا|ا)?(?![\u0621-\u065f])|مساء(?:ً)?(?![\u0621-\u065f])|ص(?![\u0621-\u065f])|م(?![\u0621-\u065f])))?(?![\d:])',
    caseSensitive: false,
  );

  static String dateTime(DateTime time, {required bool isArabic}) =>
      _format(time.hour, time.minute, isArabic);

  static String timeOfDay(TimeOfDay time, {required bool isArabic}) =>
      _format(time.hour, time.minute, isArabic);

  static String stored(String value, {required bool isArabic}) =>
      inText(value, isArabic: isArabic);

  static String schedule(Iterable<String> times, {required bool isArabic}) =>
      times
          .map((time) => stored(time, isArabic: isArabic))
          .join(isArabic ? '، ' : ', ');

  /// Formats clock values embedded in a prescription's schedule description.
  static String inText(String text, {required bool isArabic}) =>
      text.replaceAllMapped(_clock, (match) {
        var hour = int.parse(match[1]!);
        final period = match[3]?.toUpperCase();
        if (period != null && hour >= 1 && hour <= 12) {
          hour =
              hour % 12 + (period == 'PM' || period.startsWith('م') ? 12 : 0);
        }
        return _format(hour, int.parse(match[2]!), isArabic);
      });

  static String _format(int hour, int minute, bool isArabic) {
    final hour12 = (hour + 11) % 12 + 1;
    final suffix = hour < 12
        ? (isArabic ? 'ص' : 'AM')
        : (isArabic ? 'م' : 'PM');
    return '$hour12:${minute.toString().padLeft(2, '0')} $suffix';
  }
}
