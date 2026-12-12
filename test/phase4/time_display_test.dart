import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wasfa/core/utils/time_format.dart';

void main() {
  for (final (raw, hours, minutes, ar, en) in [
    ('00:00', 0, 0, '12:00 ص', '12:00 AM'),
    ('09:00', 9, 0, '9:00 ص', '9:00 AM'),
    ('12:00', 12, 0, '12:00 م', '12:00 PM'),
    ('15:37', 15, 37, '3:37 م', '3:37 PM'),
    ('23:59', 23, 59, '11:59 م', '11:59 PM'),
  ]) {
    test('formats $raw in Arabic and English for every input type', () {
      final dateTime = DateTime(2026, 12, 11, hours, minutes);
      final clock = TimeOfDay(hour: hours, minute: minutes);
      for (final (isArabic, expected) in [(true, ar), (false, en)]) {
        expect(ClockDisplay.stored(raw, isArabic: isArabic), expected);
        expect(ClockDisplay.dateTime(dateTime, isArabic: isArabic), expected);
        expect(ClockDisplay.timeOfDay(clock, isArabic: isArabic), expected);
      }
    });
  }

  test(
    'formats embedded clock values without changing other prescription text',
    () {
      expect(
        ClockDisplay.inText('09:00 صباحاً، ثم 21:00 بعد الأكل', isArabic: true),
        '9:00 ص، ثم 9:00 م بعد الأكل',
      );
      expect(
        ClockDisplay.inText('12:00 AM and 3:37 PM', isArabic: true),
        '12:00 ص and 3:37 م',
      );
      expect(
        ClockDisplay.inText('1 tablet, 20 mg', isArabic: false),
        '1 tablet, 20 mg',
      );
    },
  );
}
