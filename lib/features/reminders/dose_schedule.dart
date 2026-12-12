import 'package:material_ui/material_ui.dart';

class DoseScheduleSuggestion {
  const DoseScheduleSuggestion({
    required this.times,
    required this.requiresConfirmation,
  });

  final List<TimeOfDay> times;
  final bool requiresConfirmation;

  List<String> get formattedTimes =>
      times.map(DoseScheduleParser.formatTime).toList();
}

class DoseScheduleParser {
  const DoseScheduleParser._();

  static DoseScheduleSuggestion parse(String frequency) {
    final normalized = _normalize(frequency).toLowerCase();
    if (_containsAny(normalized, [
      'bedtime',
      'before sleep',
      'at night',
      'قبل النوم',
      'وقت النوم',
    ])) {
      return _suggestion(const ['22:00']);
    }

    if (_containsAny(normalized, [
      'q.i.d',
      'qid',
      '4 times',
      'four times',
      '4 مرات',
      'اربع مرات',
      'أربع مرات',
      'كل 6 ساعات',
      'every 6 hours',
      'q6h',
    ])) {
      return _suggestion(const ['07:00', '13:00', '19:00', '00:00']);
    }

    if (_containsAny(normalized, [
      't.i.d',
      'tid',
      '3 times',
      'three times',
      '3 مرات',
      'ثلاث مرات',
      'كل 8 ساعات',
      'every 8 hours',
      'q8h',
    ])) {
      return _suggestion(const ['08:00', '14:00', '21:00']);
    }

    if (_containsAny(normalized, [
      'b.i.d',
      'bid',
      'twice daily',
      'twice a day',
      '2 times',
      'two times',
      'مرتين',
      'مرتان',
      'كل 12 ساعة',
      'every 12 hours',
      'q12h',
    ])) {
      return _suggestion(const ['09:00', '21:00']);
    }

    if (_containsAny(normalized, [
      'once daily',
      'once a day',
      '1 time',
      'one time',
      'مرة يوم',
      'مرة واحدة',
      'مرة باليوم',
      'مرة يوميا',
      'مرة يوميًا',
      'صباح',
      'morning',
      'daily',
      'od',
    ])) {
      return _suggestion(const ['09:00']);
    }

    return _suggestion(const ['09:00'], requiresConfirmation: true);
  }

  static String formatTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  static TimeOfDay parseTime(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
    if (match == null) throw FormatException('Invalid dose time: $value');
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) {
      throw FormatException('Invalid dose time: $value');
    }
    return TimeOfDay(hour: hour, minute: minute);
  }

  static DoseScheduleSuggestion _suggestion(
    List<String> values, {
    bool requiresConfirmation = false,
  }) {
    return DoseScheduleSuggestion(
      times: List.unmodifiable(values.map(parseTime)),
      requiresConfirmation: requiresConfirmation,
    );
  }

  static bool _containsAny(String text, List<String> terms) =>
      terms.any(text.contains);

  static String _normalize(String value) {
    const eastern = '٠١٢٣٤٥٦٧٨٩';
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    final output = StringBuffer();
    for (final rune in value.runes) {
      final char = String.fromCharCode(rune);
      final easternIndex = eastern.indexOf(char);
      final persianIndex = persian.indexOf(char);
      if (easternIndex >= 0) {
        output.write(easternIndex);
      } else if (persianIndex >= 0) {
        output.write(persianIndex);
      } else {
        output.write(char);
      }
    }
    return output.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

String formatOverdueDuration(Duration elapsed, {required bool isArabic}) {
  final totalMinutes = elapsed.inMinutes.clamp(0, 1 << 52);
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (!isArabic) {
    final parts = [
      if (hours > 0) '${hours}h',
      if (minutes > 0 || hours == 0)
        hours == 0 ? '$minutes min' : '${minutes}m',
    ];
    return '${parts.join(' ')} overdue';
  }
  final parts = [
    if (hours > 0)
      switch (hours) {
        1 => 'ساعة',
        2 => 'ساعتين',
        >= 3 && <= 10 => '$hours ساعات',
        _ => '$hours ساعة',
      },
    if (minutes > 0 || hours == 0)
      switch (minutes) {
        1 => 'دقيقة',
        2 => 'دقيقتين',
        >= 3 && <= 10 => '$minutes دقائق',
        _ => '$minutes دقيقة',
      },
  ];
  return 'متأخرة من ${parts.join(' و')}';
}
