import '../../theme/wasfa_theme.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_strings.dart';
import '../../core/utils/time_format.dart';
import '../../core/ai/prescription_models.dart';
import 'dose_schedule.dart';
import 'reminder_settings_storage.dart';

Future<MedicationReminderSettings?> showScheduleEditor(
  BuildContext context, {
  required PrescriptionMedicine medicine,
  required MedicationReminderSettings initial,
  VoidCallback? onTest,
}) {
  return showModalBottomSheet<MedicationReminderSettings>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ScheduleEditor(
      medicine: medicine,
      initial: initial,
      onTest: onTest,
    ),
  );
}

class ScheduleActions extends StatelessWidget {
  const ScheduleActions({required this.times, required this.onEdit, super.key});

  final List<String> times;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final time in times)
          ActionChip(
            avatar: const Icon(Icons.schedule_rounded, size: 18),
            label: Text(ClockDisplay.stored(time, isArabic: strings.isArabic)),
            tooltip: strings.text('reminder.editTimes'),
            onPressed: onEdit,
          ),
        TextButton.icon(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: Text(strings.text('reminder.editTimes')),
        ),
      ],
    );
  }
}

class _ScheduleEditor extends StatefulWidget {
  const _ScheduleEditor({
    required this.medicine,
    required this.initial,
    this.onTest,
  });

  final PrescriptionMedicine medicine;
  final MedicationReminderSettings initial;
  final VoidCallback? onTest;

  @override
  State<_ScheduleEditor> createState() => _ScheduleEditorState();
}

class _ScheduleEditorState extends State<_ScheduleEditor> {
  late bool _enabled = widget.initial.enabled;
  late List<String> _times = widget.initial.times.toSet().toList()..sort();
  late DateTime? _start = widget.initial.courseStartDate;
  bool _duplicate = false;

  Future<void> _pickTime([int? index]) async {
    final initial = index == null
        ? const TimeOfDay(hour: 9, minute: 0)
        : DoseScheduleParser.parseTime(_times[index]);
    final picked = await showDialog<TimeOfDay>(
      context: context,
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
        child: WasfaTimePickerDialog(initialTime: initial),
      ),
    );
    if (picked == null || !mounted) return;
    final time = DoseScheduleParser.formatTime(picked);
    setState(() {
      _duplicate = _times.contains(time) && (index == null || _times[index] != time);
      if (_duplicate) return;
      if (index != null) _times.removeAt(index);
      _times = [..._times, time]..sort();
    });
  }

  Future<void> _selectStart() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _start ?? today,
      firstDate: DateTime(2000),
      lastDate: _start != null && _start!.isAfter(today) ? _start! : today,
    );
    if (mounted && picked != null) setState(() => _start = picked);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.text('reminder.editTitle'), style: theme.textTheme.titleLarge),
            Text(widget.medicine.brandName, style: theme.textTheme.bodyMedium),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _enabled,
              title: Text(strings.text('reminder.enabled')),
              onChanged: (enabled) => setState(() {
                _enabled = enabled;
                if (enabled && _times.isEmpty) {
                  _times = DoseScheduleParser.parse(widget.medicine.frequency).formattedTimes;
                }
              }),
            ),
            if (DoseScheduleParser.parse(widget.medicine.frequency).requiresConfirmation)
              Text(strings.text('reminder.confirmWithPharmacist'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (label, frequency) in const [
                  ('reminder.once', 'once daily'),
                  ('reminder.twice', 'twice daily'),
                  ('reminder.three', 'three times daily'),
                  ('reminder.bed', 'bedtime'),
                ])
                  ActionChip(
                    label: Text(strings.text(label)),
                    onPressed: () => setState(() {
                      _times = DoseScheduleParser.parse(frequency).formattedTimes;
                      _duplicate = false;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < _times.length; i++)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.schedule_rounded),
                      label: Text(ClockDisplay.stored(_times[i], isArabic: strings.isArabic)),
                      onPressed: () => _pickTime(i),
                    ),
                  ),
                  IconButton(
                    tooltip: strings.text('reminder.removeTime'),
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: _enabled && _times.length == 1
                        ? null
                        : () => setState(() {
                          _times.removeAt(i);
                          _duplicate = false;
                        }),
                  ),
                ],
              ),
            if (_duplicate)
              Text(strings.text('reminder.duplicateTime'), style: theme.textTheme.bodySmall),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.add),
                label: Text(strings.text('reminder.addTime')),
                onPressed: () => _pickTime(),
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined),
              label: Text(_start == null
                  ? strings.text('reminder.setCourseStart')
                  : '${strings.text('reminder.courseStart')} · ${MaterialLocalizations.of(context).formatCompactDate(_start!)}'),
              onPressed: _selectStart,
            ),
            if (_start != null)
              TextButton(
                onPressed: () => setState(() => _start = null),
                child: Text(strings.text('reminder.clearCourseStart')),
              ),
            if (widget.onTest != null)
              TextButton.icon(
                onPressed: widget.onTest,
                icon: const Icon(Icons.notifications_active_outlined),
                label: Text(strings.text('reminder.testNow')),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(context, MedicationReminderSettings(
                enabled: _enabled,
                times: List.unmodifiable(_times),
                courseStartDate: _start,
              )),
              child: Text(strings.text('common.save')),
            ),
          ],
        ),
      ),
    );
  }
}

class WasfaTimePickerDialog extends StatefulWidget {
  const WasfaTimePickerDialog({required this.initialTime, super.key});

  final TimeOfDay initialTime;

  @override
  State<WasfaTimePickerDialog> createState() => _WasfaTimePickerDialogState();
}

class _WasfaTimePickerDialogState extends State<WasfaTimePickerDialog> {
  late int _hour12;
  late int _minute;
  late bool _isPm;
  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;

  @override
  void initState() {
    super.initState();
    _isPm = widget.initialTime.period == DayPeriod.pm;
    _hour12 = widget.initialTime.hourOfPeriod == 0
        ? 12
        : widget.initialTime.hourOfPeriod;
    _minute = widget.initialTime.minute;
    _hourController = FixedExtentScrollController(initialItem: _hour12 - 1);
    _minuteController = FixedExtentScrollController(initialItem: _minute);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    super.dispose();
  }

  TimeOfDay get _selectedTime => TimeOfDay(
    hour: (_hour12 % 12) + (_isPm ? 12 : 0),
    minute: _minute,
  );

  String _twoDigits(int value) => value.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final p = WasfaPalette.of(context);
    final isArabic = strings.isArabic;
    final amLabel = isArabic ? 'ص' : 'AM';
    final pmLabel = isArabic ? 'م' : 'PM';

    Widget periodChip({required String label, required bool selected, required VoidCallback onTap}) {
      return Expanded(
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: selected ? p.accentLime : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                color: selected ? p.inkBlack : p.inkMuted,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    Widget buildWheel({
      required FixedExtentScrollController controller,
      required int count,
      required int selectedValue,
      required int Function(int index) valueForIndex,
      required String Function(int value) format,
      required ValueChanged<int> onChanged,
    }) {
      return SizedBox(
        width: 84,
        height: 184,
        child: ListWheelScrollView.useDelegate(
          controller: controller,
          itemExtent: 46,
          diameterRatio: 1.5,
          perspective: 0.003,
          physics: const FixedExtentScrollPhysics(),
          overAndUnderCenterOpacity: 0.38,
          onSelectedItemChanged: (rawIndex) {
            HapticFeedback.selectionClick();
            onChanged(valueForIndex(rawIndex % count));
          },
          childDelegate: ListWheelChildLoopingListDelegate(
            children: [
              for (var i = 0; i < count; i++)
                Center(
                  child: Text(
                    format(valueForIndex(i)),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: valueForIndex(i) == selectedValue
                          ? p.inkBlack
                          : p.inkPrimary,
                      fontWeight: valueForIndex(i) == selectedValue
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: theme.colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isArabic ? 'اختيار الوقت' : 'Select time',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: p.inkPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$_hour12:${_twoDigits(_minute)} ${_isPm ? pmLabel : amLabel}',
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: p.inkPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: p.surfaceSoft,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    periodChip(
                      label: amLabel,
                      selected: !_isPm,
                      onTap: () => setState(() => _isPm = false),
                    ),
                    periodChip(
                      label: pmLabel,
                      selected: _isPm,
                      onTap: () => setState(() => _isPm = true),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Directionality(
                textDirection: TextDirection.ltr,
                child: SizedBox(
                  height: 184,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      IgnorePointer(
                        child: Container(
                          height: 48,
                          margin: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: p.accentLime,
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          buildWheel(
                            controller: _hourController,
                            count: 12,
                            selectedValue: _hour12,
                            valueForIndex: (i) => i + 1,
                            format: _twoDigits,
                            onChanged: (v) => setState(() => _hour12 = v),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              ':',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                color: p.inkBlack,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          buildWheel(
                            controller: _minuteController,
                            count: 60,
                            selectedValue: _minute,
                            valueForIndex: (i) => i,
                            format: _twoDigits,
                            onChanged: (v) => setState(() => _minute = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(strings.text('common.cancel')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(_selectedTime),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        shape: const StadiumBorder(),
                        backgroundColor: p.actionPrimaryBg,
                        foregroundColor: p.actionPrimaryFg,
                      ),
                      child: Text(isArabic ? 'حسناً' : 'OK'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
