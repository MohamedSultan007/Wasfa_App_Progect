part of '../home_screen.dart';

class _NavigationDestination extends StatelessWidget {
  const _NavigationDestination({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? WasfaPalette.of(context).accentLime
                : Colors.transparent,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSwitcher(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: Icon(
                  icon,
                  key: ValueKey(selected),
                  color: selected
                      ? WasfaPalette.of(context).inkBlack
                      : colors.onSurfaceVariant,
                  size: 22,
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: selected
                        ? WasfaPalette.of(context).inkBlack
                        : colors.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    required this.tooltip,
    required this.onTap,
    this.icon,
    this.label,
  });

  final String tooltip;
  final IconData? icon;
  final String? label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: WasfaPalette.of(context).surfaceSoft,
        shape: CircleBorder(
          side: BorderSide(color: WasfaPalette.of(context).borderSubtle),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox(
            width: 40,
            height: 40,
            child: Center(
              child: label != null
                  ? Text(
                      label!,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: WasfaPalette.of(context).inkPrimary,
                      ),
                    )
                  : Icon(
                      icon,
                      size: 20,
                      color: WasfaPalette.of(context).inkPrimary,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SyncBadge extends StatelessWidget {
  const _SyncBadge({required this.cloud, required this.refreshed});
  final bool cloud;
  final bool refreshed;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: WasfaPalette.of(context).accentLime,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Wrap(
          spacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(
              cloud ? Icons.cloud_outlined : Icons.phone_android_outlined,
              size: 16,
              color: WasfaPalette.of(context).inkBlack,
            ),
            Text(
              strings.text(
                cloud
                    ? (refreshed ? 'account.cloudUpdated' : 'account.cloudSync')
                    : 'account.local',
              ),
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: WasfaPalette.of(context).inkBlack),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountMenuRow extends StatelessWidget {
  const _AccountMenuRow({
    required this.title,
    required this.icon,
    required this.onTap,
    this.destructive = false,
    this.value,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final bool destructive;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      minTileHeight: 64,
      leading: Icon(icon, color: destructive ? colors.error : colors.primary),
      title: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(color: destructive ? colors.error : colors.onSurface),
      ),
      trailing: value != null
          ? Text(value!, style: Theme.of(context).textTheme.labelLarge)
          : Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_left_rounded
                  : Icons.chevron_right_rounded,
              color: colors.onSurfaceVariant,
            ),
      onTap: onTap,
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: colors.primary, size: 26),
          ),
          const SizedBox(height: 14),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            description,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}

class CaregiverMissedDoseCard extends StatelessWidget {
  const CaregiverMissedDoseCard({
    required this.item,
    required this.contact,
    required this.onWhatsApp,
    required this.onCall,
    this.compact = false,
    this.escalationStatus,
    this.onEdit,
    super.key,
  });

  final TodayDoseItem item;
  final FamilyContact contact;
  final VoidCallback onWhatsApp;
  final VoidCallback onCall;
  final VoidCallback? onEdit;
  final bool compact;
  final String? escalationStatus;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final semantic = theme.extension<WasfaSemanticColors>()!;
    final ink = theme.colorScheme.onSurface;
    final metadata = semantic.onWarningContainer;
    final time = ClockDisplay.dateTime(item.time, isArabic: strings.isArabic);
    final contactName = isolateName(contact.name, isArabic: strings.isArabic);
    final overdue = formatOverdueDuration(
      DateTime.now().difference(item.time),
      isArabic: strings.isArabic,
    );
    return Card(
      color: semantic.warningContainer,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: WasfaPalette.of(context).warningInk),
      ),
      child: Stack(
        children: [
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 4,
            child: ColoredBox(color: WasfaPalette.of(context).warningInk),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  strings.text('reminder.missedDoseTitle'),
                  style: theme.textTheme.titleMedium?.copyWith(color: ink),
                ),
                const SizedBox(height: 6),
                Text(
                  '${strings.medicineValue(item.medicine.brandName, keepName: true)} · $time · $overdue',
                  style: theme.textTheme.bodyMedium?.copyWith(color: metadata),
                ),
                if (!compact)
                  Text(
                    strings
                        .text('reminder.checkInWith')
                        .replaceFirst('{name}', contactName),
                    style: theme.textTheme.bodySmall?.copyWith(color: metadata),
                  ),
                if (escalationStatus case final status?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: StatusBadge(
                      label: status,
                      icon: Icons.notifications_outlined,
                      foreground: ink,
                      background: theme.colorScheme.surface,
                      preferredLines: 3,
                      key: const Key('caregiver-alert-status'),
                    ),
                  ),
                if (onEdit case final edit?)
                  ScheduleActions(
                    times: [
                      DoseScheduleParser.formatTime(
                        TimeOfDay.fromDateTime(item.time),
                      ),
                    ],
                    onEdit: edit,
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: onWhatsApp,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    backgroundColor: WasfaPalette.of(context).actionPrimaryBg,
                    foregroundColor: WasfaPalette.of(context).actionPrimaryFg,
                    iconColor: WasfaPalette.of(context).actionPrimaryFg,
                  ),
                  icon: const Icon(Icons.chat_outlined, size: 18),
                  label: Text(
                    strings
                        .text('reminder.notifyFamily')
                        .replaceFirst('{name}', contactName),
                    textAlign: TextAlign.center,
                    softWrap: true,
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: onCall,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    foregroundColor: ink,
                    side: BorderSide(color: metadata),
                  ),
                  icon: const Icon(Icons.call_outlined, size: 18),
                  label: Text(
                    strings.text('reminder.callFamily'),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DoseItemCard extends StatefulWidget {
  final VoidCallback onDetails;
  const _DoseItemCard({
    required this.onDetails,
    required this.voice,
    super.key,
    required this.item,
    required this.onToggleTaken,
    required this.onEdit,
    required this.onSkip,
  });
  final VoidCallback onEdit;

  final VoiceAssistantService voice;
  final TodayDoseItem item;
  final VoidCallback onToggleTaken;
  final VoidCallback onSkip;

  @override
  State<_DoseItemCard> createState() => _DoseItemCardState();
}

class _DoseItemCardState extends State<_DoseItemCard>
    with AutomaticKeepAliveClientMixin<_DoseItemCard> {
  // Leaving the viewport must not discard rows already laid out for today.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final item = widget.item;
    final theme = Theme.of(context);
    final strings = AppStrings.of(context);
    final semantic = theme.extension<WasfaSemanticColors>()!;
    final p = WasfaPalette.of(context);
    final taken = item.status == DoseStatus.taken;
    final skipped = item.status == DoseStatus.skipped;
    final upcoming = item.status == DoseStatus.upcoming;
    final overdue = item.status == DoseStatus.overdue;
    final radius = BorderRadius.circular(22);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: p.borderSubtle),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: widget.onDetails,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        strings.medicineValue(
                          item.medicine.brandName,
                          keepName: true,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    ActionChip(
                      avatar: overdue
                          ? Icon(
                              Icons.schedule,
                              size: 16,
                              color: semantic.onWarningContainer,
                            )
                          : null,
                      backgroundColor: upcoming
                          ? p.accentLime
                          : overdue
                          ? semantic.warningContainer
                          : p.surfaceSoft,
                      side: BorderSide.none,
                      label: Text(
                        ClockDisplay.dateTime(
                          item.time,
                          isArabic: strings.isArabic,
                        ),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: upcoming
                              ? p.inkBlack
                              : overdue
                              ? semantic.onWarningContainer
                              : p.inkPrimary,
                        ),
                      ),
                      tooltip: strings.text('reminder.editTimes'),
                      onPressed: widget.onEdit,
                    ),
                    if (!taken && !skipped)
                      IconButton(
                        tooltip: strings.text('home.skipDose'),
                        onPressed: widget.onSkip,
                        icon: const Icon(Icons.skip_next_outlined, size: 19),
                      ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${strings.text('home.dosage')}: ${strings.medicineValue(item.medicine.dosage)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    VoiceReadButton.lazy(
                      compact: true,
                      service: widget.voice,
                      cardId: item.key,
                      languageCode: strings.languageCode,
                      slowerForLargeText:
                          WasfaSettingsScope.of(context).textSize !=
                          WasfaTextSize.balanced,
                      buildText: () => medicineVoiceText(
                        item.medicine,
                        languageCode: strings.languageCode,
                        unknownPurpose: strings.text('purpose.unknown'),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: FilledButton(
                        onPressed: widget.onToggleTaken,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          shape: const StadiumBorder(),
                          backgroundColor: taken
                              ? p.accentLime
                              : p.actionPrimaryBg,
                          foregroundColor: taken
                              ? p.inkBlack
                              : p.actionPrimaryFg,
                        ),
                        child: Text(
                          strings.text(
                            skipped
                                ? 'home.undoSkip'
                                : taken
                                ? 'home.statusTaken'
                                : 'home.markTaken',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayMedicineCard extends StatelessWidget {
  const _TodayMedicineCard({
    required this.medicine,
    required this.details,
    required this.taken,
    required this.needsReview,
    required this.showActions,
    required this.cardId,
    required this.voiceAssistantService,
    required this.onToggleTaken,
    required this.onEdit,
    required this.onDelete,
    required this.reminderSettings,
    required this.onEditReminders,
    required this.onDetails,
  });

  final PrescriptionMedicine medicine;
  final DrugDetails? details;
  final bool taken;
  final bool needsReview;
  final bool showActions;
  final String cardId;
  final VoiceAssistantService voiceAssistantService;
  final VoidCallback onToggleTaken;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final MedicationReminderSettings reminderSettings;
  final VoidCallback onEditReminders;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppStrings.of(context);
    final semantic = theme.extension<WasfaSemanticColors>()!;
    final statusLabel = needsReview
        ? strings.text('home.statusReview')
        : taken
        ? strings.text('home.statusTaken')
        : strings.text('home.statusUpcoming');
    final statusColor = needsReview
        ? semantic.reviewText
        : taken
        ? semantic.takenText
        : semantic.upcomingText;
    final statusBackground = needsReview
        ? semantic.reviewContainer
        : taken
        ? semantic.takenContainer
        : semantic.upcomingContainer;

    final info = details?.info;
    final brand = strings.isArabic && info != null && info.arabicName.isNotEmpty
        ? info.arabicName
        : strings.medicineValue(medicine.brandName, keepName: true);
    final ingredient = info?.activeIngredient.isNotEmpty == true
        ? info!.activeIngredient
        : medicine.groundingIngredient;
    final price = info?.price ?? medicine.price;
    return Semantics(
      container: true,
      label:
          '${strings.medicineValue(medicine.brandName, keepName: true)}. ${strings.text('home.dosage')}: ${strings.medicineValue(medicine.dosage)}. $statusLabel',
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(
                color: theme.colorScheme.outlineVariant,
                width: 1,
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  brand,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge,
                ),
                Text(
                  ingredient.isEmpty ? medicine.englishTradeName : ingredient,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                StatusBadge(
                  label: statusLabel,
                  foreground: statusColor,
                  background: statusBackground,
                  icon: needsReview
                      ? Icons.fact_check_outlined
                      : taken
                      ? Icons.check_circle_outline_rounded
                      : Icons.schedule_rounded,
                ),
                if (needsReview) ...[
                  const SizedBox(height: 8),
                  Text(
                    strings.text('home.reviewBadge'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: semantic.reviewText,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  '${strings.text('home.dosage')}: ${strings.medicineValue(medicine.dosage)}',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  '${strings.text('home.schedule')}: ${strings.schedule(medicine.frequency)}',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  '${strings.text('home.meal')}: ${strings.medicineValue(medicine.mealTiming)}',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  '${strings.text('review.simple')}: '
                  '${strings.explanation(medicine)}',
                  style: theme.textTheme.bodyMedium,
                ),
                if (medicine
                    .foodAdviceFor(strings.isArabic ? 'ar' : 'en')
                    .trim()
                    .isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    strings.medicineValue(
                      medicine.foodAdviceFor(strings.languageCode),
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                if (reminderSettings.courseStartDate case final startDate?) ...[
                  const SizedBox(height: 8),
                  if (CourseProgress.fromMedicine(
                        medicine,
                        startDate: startDate,
                      )
                      case final progress?)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings
                              .text('reminder.courseProgress')
                              .replaceFirst(
                                '{current}',
                                '${progress.currentDay}',
                              )
                              .replaceFirst('{total}', '${progress.totalDays}'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        if (progress.completed)
                          Text(
                            strings.text('reminder.courseCompleted'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: semantic.onWarningContainer,
                            ),
                          )
                        else if (progress.daysRemaining <= 2)
                          Text(
                            strings.text('reminder.courseEndingSoon'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: semantic.onWarningContainer,
                            ),
                          ),
                      ],
                    ),
                ],
                const SizedBox(height: 8),
                ScheduleActions(
                  times: reminderSettings.times,
                  onEdit: onEditReminders,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: VoiceReadButton(
                    service: voiceAssistantService,
                    cardId: cardId,
                    text: medicineVoiceText(
                      medicine,
                      languageCode: strings.isArabic ? 'ar' : 'en',
                      unknownPurpose: strings.text('purpose.unknown'),
                    ),
                    languageCode: strings.isArabic ? 'ar' : 'en',
                    slowerForLargeText:
                        WasfaSettingsScope.of(context).textSize !=
                        WasfaTextSize.balanced,
                  ),
                ),
                const Divider(),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: CatalogueLabel(
                        color: theme.colorScheme.secondaryContainer,
                        text: price == null
                            ? "${strings.text('medicine.price')} · —"
                            : formatEgp(price, strings),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: CatalogueLabel(
                        color: WasfaPalette.of(context).accentLime,
                        text: strings
                            .text('medicine.alternativeCount')
                            .replaceFirst(
                              '{n}',
                              details == null
                                  ? '—'
                                  : '${details!.alternatives.length}',
                            ),
                      ),
                    ),
                  ],
                ),
                if (showActions)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: onDetails,
                      icon: const Icon(Icons.arrow_forward_rounded),
                      label: Text(strings.text('review.details')),
                    ),
                  ),
                if (showActions || !needsReview) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (!needsReview)
                        Expanded(
                          child: FilledButton.icon(
                            style: taken
                                ? FilledButton.styleFrom(
                                    backgroundColor: WasfaPalette.of(context)
                                        .accentLime,
                                    foregroundColor: WasfaPalette.of(context)
                                        .inkBlack,
                                  )
                                : null,
                            onPressed: onToggleTaken,
                            icon: Icon(
                              taken
                                  ? Icons.undo_rounded
                                  : Icons.check_circle_outline_rounded,
                              size: 20,
                            ),
                            label: Text(
                              taken
                                  ? strings.text('home.undoTaken')
                                  : strings.text('home.markTaken'),
                            ),
                          ),
                        ),
                      if (showActions) ...[
                        IconButton(
                          tooltip: strings.text('review.edit'),
                          onPressed: onEdit,
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: strings.text('review.delete'),
                          onPressed: onDelete,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _DoseFilter { all, upcoming, overdue, taken, review }
