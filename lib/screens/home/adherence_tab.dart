part of '../home_screen.dart';

extension _AdherenceTabExtension on _HomeScreenState {
  Widget _adherenceTab() {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final p = WasfaPalette.of(context);
    final isArabic = strings.isArabic;
    final week = _adherence;
    final today = widget.clock();
    final ratio = (week?.ratio ?? 0).clamp(0.0, 1.0);
    final percent = (ratio * 100).round();
    final takenCount =
        _todayDoses.where((d) => d.status == DoseStatus.taken).length;
    final overdueCount = _todayDoses
        .where(
          (d) =>
              d.status != DoseStatus.taken &&
              d.status != DoseStatus.skipped &&
              d.time.isBefore(today),
        )
        .length;
    final upcomingCount = _todayDoses
        .where(
          (d) =>
              d.status != DoseStatus.taken &&
              d.status != DoseStatus.skipped &&
              !d.time.isBefore(today),
        )
        .length;
    final totalToday = _todayDoses.length;
    final statusBadge = percent >= 80
        ? (isArabic ? 'التزام ممتاز' : 'Great streak')
        : percent >= 50
        ? (isArabic ? 'ماشي كويس' : 'Good pace')
        : (isArabic ? 'كمّل انتظامك' : 'Keep going');
    final medicines = widget.medicines.value;

    Widget statCard({
      required IconData icon,
      required String count,
      required String label,
      required Color badgeBg,
      required Color badgeFg,
    }) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          decoration: BoxDecoration(
            color: p.surfaceSoft,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: badgeBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 18, color: badgeFg),
              ),
              const SizedBox(height: 8),
              Text(
                count,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: p.inkPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(color: p.inkMuted),
              ),
            ],
          ),
        ),
      );
    }

    return CustomScrollView(
      key: const PageStorageKey<String>('wasfa-adherence-scroll'),
      controller: _scrollControllers[2],
      primary: false,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            104 + MediaQuery.paddingOf(context).bottom,
          ),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Text(
                strings.text('tab.adherence'),
                style: theme.textTheme.headlineMedium,
              ),
              const SizedBox(height: 4),
              Text(
                isArabic
                    ? 'ملخص التزامك اليومي والأسبوعي بكل وضوح'
                    : 'Track your daily and 7-day dose consistency',
                style: theme.textTheme.bodyMedium?.copyWith(color: p.inkMuted),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: p.accentLime,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                strings.text('reminder.weeklyAdherence'),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: p.inkBlack,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '$percent%',
                                style: theme.textTheme.displaySmall?.copyWith(
                                  color: p.inkBlack,
                                  fontWeight: FontWeight.w700,
                                  height: 1.05,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: p.inkBlack,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            statusBadge,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: p.accentLime,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 10,
                        backgroundColor: p.inkBlack.withAlpha(36),
                        valueColor: AlwaysStoppedAnimation<Color>(p.inkBlack),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isArabic
                                ? 'جرعات النهارده المكتملة'
                                : 'Completed doses today',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: p.inkBlack,
                            ),
                          ),
                        ),
                        Text(
                          '$takenCount / $totalToday',
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: p.inkBlack,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                spacing: 10,
                children: [
                  statCard(
                    icon: Icons.check_rounded,
                    count: '$takenCount',
                    label: strings.text('home.filterTaken'),
                    badgeBg: p.accentLime,
                    badgeFg: p.inkBlack,
                  ),
                  statCard(
                    icon: Icons.schedule_rounded,
                    count: '$upcomingCount',
                    label: strings.text('home.filterUpcoming'),
                    badgeBg: theme.colorScheme.surface,
                    badgeFg: p.inkPrimary,
                  ),
                  statCard(
                    icon: Icons.priority_high_rounded,
                    count: '$overdueCount',
                    label: strings.text('reminder.statusOverdue'),
                    badgeBg: overdueCount > 0
                        ? theme.colorScheme.errorContainer
                        : theme.colorScheme.surface,
                    badgeFg: overdueCount > 0
                        ? theme.colorScheme.onErrorContainer
                        : p.inkPrimary,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              RepaintBoundary(
                key: const Key('home-adherence-paint'),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: p.surfaceSoft),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              isArabic ? 'سجل آخر 7 أيام' : 'Last 7 days',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: p.accentLime,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              isArabic ? 'اليوم' : 'Today',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: p.inkBlack,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var i = 0; i < 7; i++)
                            Expanded(
                              child: Builder(
                                builder: (context) {
                                  final day = _adherenceDays.isEmpty
                                      ? DateTime(
                                          today.year,
                                          today.month,
                                          today.day - 6 + i,
                                        )
                                      : _adherenceDays[i];
                                  final dayRatio =
                                      (week?.dailyRatios[i] ?? 0).clamp(
                                        0.0,
                                        1.0,
                                      );
                                  final isToday = i == 6;
                                  final dayPct = (dayRatio * 100).round();
                                  return Semantics(
                                    label:
                                        '${MaterialLocalizations.of(context).formatFullDate(day)} · $dayPct%',
                                    child: ExcludeSemantics(
                                      child: Column(
                                        children: [
                                          Text(
                                            '$dayPct%',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: p.inkMuted,
                                                  fontSize: 10,
                                                ),
                                          ),
                                          const SizedBox(height: 6),
                                          Container(
                                            width: 24,
                                            height: 76,
                                            padding: const EdgeInsets.all(2),
                                            decoration: BoxDecoration(
                                              color: p.surfaceSoft,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            alignment: Alignment.bottomCenter,
                                            child: FractionallySizedBox(
                                              heightFactor: dayRatio == 0
                                                  ? 0.08
                                                  : dayRatio.clamp(0.16, 1.0),
                                              widthFactor: 1,
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  color:
                                                      dayRatio >= 0.8 || isToday
                                                      ? p.accentLime
                                                      : p.inkPrimary,
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isToday
                                                  ? p.actionPrimaryBg
                                                  : Colors.transparent,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Text(
                                              '${_weekdayLabel(day, isArabic)} ${day.day}',
                                              maxLines: 1,
                                              textAlign: TextAlign.center,
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                    color: isToday
                                                        ? p.actionPrimaryFg
                                                        : p.inkPrimary,
                                                    fontWeight: isToday
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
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
                    child: Text(
                      isArabic ? 'انتظام أدوية النهارده' : 'Medicines today',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _openTab(0),
                    child: Text(
                      isArabic ? 'جرعات النهارده' : 'Today doses',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (medicines.isEmpty)
                _EmptyCard(
                  icon: Icons.insights_outlined,
                  title: isArabic
                      ? 'لسه مفيش أدوية للمتابعة'
                      : 'No medicines to track yet',
                  description: isArabic
                      ? 'أضف أدويتك من الرئيسية عشان نتابع التزامك اليومي والأسبوعي تلقائياً.'
                      : 'Add your medicines from Home to track your daily and weekly consistency.',
                )
              else
                for (final medicine in medicines)
                  Builder(
                    builder: (context) {
                      final medDoses = _todayDoses
                          .where(
                            (d) =>
                                d.medicine.persistenceKey ==
                                medicine.persistenceKey,
                          )
                          .toList();
                      final medTaken = medDoses
                          .where((d) => d.status == DoseStatus.taken)
                          .length;
                      final medRatio = medDoses.isEmpty
                          ? 0.0
                          : (medTaken / medDoses.length).clamp(0.0, 1.0);
                      final complete =
                          medDoses.isNotEmpty && medTaken == medDoses.length;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: p.surfaceSoft),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    medicine.brandName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: complete
                                        ? p.accentLime
                                        : p.surfaceSoft,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '$medTaken / ${medDoses.length}',
                                    textDirection: TextDirection.ltr,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: complete
                                          ? p.inkBlack
                                          : p.inkPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: medRatio,
                                minHeight: 7,
                                backgroundColor: p.surfaceSoft,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  complete ? p.accentLime : p.inkPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
            ]),
          ),
        ),
      ],
    );
  }
}
