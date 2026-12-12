import 'package:wasfa/widgets/wasfa_message.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_strings.dart';
import '../../core/storage/local_key_value_store.dart';
import '../../theme/wasfa_theme.dart';
import '../../widgets/status_badge.dart';
import 'auto_whatsapp_escalation_service.dart';
import 'family_contacts_storage.dart';
import 'family_share_service.dart';

class EscalationSettingsCard extends StatefulWidget {
  const EscalationSettingsCard({
    required this.store,
    required this.contact,
    required this.globalEnabled,
    required this.onSaved,
    required this.simulate,
    this.header,
    this.manualAction,
    super.key,
  });

  final Widget? header;
  final Widget? manualAction;
  final LocalKeyValueStore store;
  final FamilyContact? contact;
  final bool globalEnabled;
  final Future<void> Function() onSaved;
  final Future<EscalationReceipt?> Function(
    AutoEscalationSettings,
    FamilyContact,
  )
  simulate;

  @override
  State<EscalationSettingsCard> createState() => _EscalationSettingsCardState();
}

class _EscalationSettingsCardState extends State<EscalationSettingsCard> {
  late Future<AutoEscalationSettings> _settings;
  EscalationReceipt? _simulation;
  bool _busy = false;
  bool _sending = false;
  String? _simulationHint;

  @override
  void initState() {
    super.initState();
    _settings = AutoEscalationSettings.load(widget.store);
  }

  Future<void> _configure(AutoEscalationSettings settings) async {
    final strings = AppStrings.of(context);
    final updated = await showModalBottomSheet<AutoEscalationSettings>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) =>
          _EscalationSheet(settings: settings, contact: widget.contact),
    );
    if (!mounted || updated == null) return;
    setState(() => _busy = true);
    try {
      await updated.save(widget.store);
      if (!mounted) return;
      setState(() {
        _settings = Future.value(updated);
        _simulation = null;
        _simulationHint = null;
      });
      await widget.onSaved();
    } on Exception {
      if (mounted) _showFailure(strings);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _simulate(AutoEscalationSettings settings) async {
    if (_busy) return;
    final contact = widget.contact;
    final phone = FamilyShareService.normalizeEgyptianMobile(
      contact?.phone ?? '',
    );
    final hint = switch ((phone, widget.globalEnabled, settings.enabled)) {
      (null, _, _) => 'family.autoChooseCaregiver',
      (_, false, _) => 'family.autoEnableGlobal',
      (_, _, false) => 'family.autoEnableFirst',
      _ when !settings.canSend(contact) => 'family.autoSaveChannel',
      _ => null,
    };
    setState(() {
      _simulation = null;
      _simulationHint = hint;
      _busy = hint == null;
      _sending = hint == null;
    });
    if (hint != null) return;

    try {
      final receipt = await widget.simulate(settings, contact!);
      if (!mounted) return;
      setState(() {
        _simulation = receipt;
        if (receipt == null) _simulationHint = 'family.autoError';
      });
    } on Exception {
      if (mounted) setState(() => _simulationHint = 'family.autoError');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _sending = false;
        });
      }
    }
  }

  void _showFailure(AppStrings strings) {
    showWasfaMessage(context, Text(strings.text('family.autoError')));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    return FutureBuilder(
      future: _settings,
      builder: (context, snapshot) {
        final settings = snapshot.data ?? const AutoEscalationSettings();
        final contact = widget.contact;
        final configured = settings.canSend(contact);
        final active = settings.enabled && widget.globalEnabled && configured;
        final status = !settings.enabled || !widget.globalEnabled
            ? 'family.autoOff'
            : active
            ? 'family.autoActive'
            : switch (settings.channel) {
                WhatsAppChannel.metaCloudApi => 'family.metaNeedsConfig',
                WhatsAppChannel.webhook => 'family.webhookNeedsConfig',
                WhatsAppChannel.callMeBot => 'family.autoNeedsKey',
              };
        return Card(
          color: theme.colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.header case final header?) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: WasfaPalette.of(context).surfaceSoft,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: header,
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  strings.text('family.autoTitle'),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                StatusBadge(
                  key: const Key('family-escalation-status'),
                  label: strings.text(status),
                  icon: active
                      ? Icons.check_circle_outline
                      : Icons.info_outline,
                  foreground: active
                      ? WasfaPalette.of(context).inkBlack
                      : theme.colorScheme.onSurface,
                  background: active
                      ? WasfaPalette.of(context).accentLime
                      : theme
                                .extension<WasfaSemanticColors>()
                                ?.warningContainer ??
                            theme.colorScheme.surfaceContainerHighest,
                  preferredLines: 2,
                ),
                const SizedBox(height: 6),
                Text(_channelLabel(strings, settings.channel)),
                const SizedBox(height: 12),
                if (widget.manualAction case final manual?) ...[
                  manual,
                  const SizedBox(height: 8),
                ],
                FilledButton.icon(
                  onPressed: _busy ? null : () => _simulate(settings),
                  icon: _sending
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_outlined),
                  label: Text(strings.text('family.autoSimulate')),
                ),
                if (_simulationHint case final hint?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(strings.text(hint)),
                  ),
                if (_simulation case final receipt?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        '${strings.text('family.autoDemo')} · ${receipt.label(strings.isArabic)}'
                        '${receipt.messageId == null ? '' : '\n${strings.text('family.autoMessageId')} ${receipt.messageId}'}'
                        '${receipt.result == AlertResult.unconfirmed && receipt.failure != MetaAlertFailure.rejected && receipt.providerCode != null ? '\n${strings.text('family.autoCode')} ${receipt.providerCode}' : ''}',
                      ),
                    ),
                  ),
                OutlinedButton(
                  onPressed:
                      _busy ||
                          snapshot.connectionState == ConnectionState.waiting
                      ? null
                      : snapshot.hasError
                      ? () => setState(() {
                          _settings = AutoEscalationSettings.load(widget.store);
                        })
                      : () => _configure(settings),
                  child: Text(
                    strings.text(
                      snapshot.hasError
                          ? 'common.retry'
                          : 'family.autoConfigure',
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _channelLabel(AppStrings strings, WhatsAppChannel channel) =>
    switch (channel) {
      WhatsAppChannel.metaCloudApi => strings.text('family.metaChannel'),
      WhatsAppChannel.callMeBot => 'CallMeBot',
      WhatsAppChannel.webhook => strings.text('family.webhookChannel'),
    };

class _EscalationSheet extends StatefulWidget {
  const _EscalationSheet({required this.settings, required this.contact});
  final AutoEscalationSettings settings;
  final FamilyContact? contact;

  @override
  State<_EscalationSheet> createState() => _EscalationSheetState();
}

class _EscalationSheetState extends State<_EscalationSheet> {
  final _form = GlobalKey<FormState>();
  late final _phone = FamilyShareService.normalizeEgyptianMobile(
    widget.contact?.phone ?? '',
  );
  late final _apiKey = TextEditingController(
    text: _phone == widget.settings.caregiverPhone
        ? widget.settings.apiKey
        : '',
  );
  late final _webhook = TextEditingController(
    text: _phone == widget.settings.caregiverPhone
        ? widget.settings.webhook
        : '',
  );
  late final _metaId = TextEditingController(
    text: widget.settings.effectiveMetaId,
  );
  late final _metaToken = TextEditingController(
    text: widget.settings.effectiveMetaToken,
  );
  late final _metaTemplate = TextEditingController(
    text: widget.settings.metaTemplateName,
  );
  late WhatsAppChannel _channel = widget.settings.channel;
  bool _showToken = false;
  late bool _templateDetails = widget.settings.metaTemplateIncludesDoseDetails;
  late bool _enabled = widget.settings.enabled;
  late int _threshold = widget.settings.thresholdMinutes;

  @override
  void dispose() {
    _apiKey.dispose();
    _webhook.dispose();
    _metaId.dispose();
    _metaToken.dispose();
    _metaTemplate.dispose();
    super.dispose();
  }

  Future<void> _openGuide() async {
    final uri = _channel == WhatsAppChannel.metaCloudApi
        ? Uri.https(
            'developers.facebook.com',
            '/docs/whatsapp/cloud-api/get-started',
          )
        : Uri.https('www.callmebot.com', '/blog/free-api-whatsapp-messages/');
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // Keep the sheet usable when the device has no browser.
    }
    if (!mounted) return;
    showWasfaMessage(
      context,
      Text(AppStrings.of(context).text('family.autoError')),
    );
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      AutoEscalationSettings(
        enabled: _enabled,
        thresholdMinutes: _threshold,
        apiKey: _apiKey.text.trim(),
        webhook: _webhook.text.trim(),
        caregiverPhone: _phone ?? '',
        channel: _channel,
        metaPhoneNumberId: _metaId.text.trim(),
        metaAccessToken: _metaToken.text.trim(),
        metaTemplateName: _metaTemplate.text.trim(),
        metaTemplateIncludesDoseDetails: _templateDetails,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final meta = _channel == WhatsAppChannel.metaCloudApi;
    final provider = _channelLabel(strings, _channel);
    final guideIsNeeded = meta
        ? _metaId.text.trim().isEmpty || _metaToken.text.trim().isEmpty
        : _apiKey.text.trim().isEmpty;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Form(
                key: _form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      strings.text('family.autoTitle'),
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(strings.text('family.autoEnable')),
                      value: _enabled,
                      onChanged: (value) => setState(() => _enabled = value),
                    ),
                    _LabeledSetting(
                      label: strings.text('family.autoChannel'),
                      child: DropdownButtonFormField<WhatsAppChannel>(
                        initialValue: _channel,
                        isExpanded: true,
                        isDense: false,
                        selectedItemBuilder: (_) => [
                          for (final channel in WhatsAppChannel.values)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                _channelLabel(strings, channel),
                                softWrap: true,
                              ),
                            ),
                        ],
                        items: [
                          for (final channel in WhatsAppChannel.values)
                            DropdownMenuItem(
                              value: channel,
                              child: Text(_channelLabel(strings, channel)),
                            ),
                        ],
                        itemHeight: null,
                        onChanged: (value) {
                          if (value != null) setState(() => _channel = value);
                        },
                      ),
                    ),
                    _LabeledSetting(
                      label: strings.text('family.autoThreshold'),
                      child: DropdownButtonFormField<int>(
                        initialValue: _threshold,
                        isExpanded: true,
                        items: [
                          for (final minutes in [60, 90, 120])
                            DropdownMenuItem(
                              value: minutes,
                              child: Text(
                                '$minutes ${strings.text('reminder.minutes')}',
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) _threshold = value;
                        },
                      ),
                    ),
                    if (_channel != WhatsAppChannel.webhook)
                      Card(
                        margin: const EdgeInsets.only(top: 16),
                        elevation: 0,
                        color: theme.colorScheme.surfaceContainerLow,
                        child: ExpansionTile(
                          key: ValueKey(_channel),
                          title: Text(strings.text('family.autoSetupGuide')),
                          subtitle: Text(provider),
                          initiallyExpanded: guideIsNeeded,
                          childrenPadding: const EdgeInsets.fromLTRB(
                            16,
                            0,
                            16,
                            8,
                          ),
                          children: [
                            Text(
                              strings.text(
                                meta ? 'family.metaSteps' : 'family.autoSteps',
                              ),
                            ),
                            TextButton(
                              onPressed: _openGuide,
                              child: Text(
                                strings.text(
                                  meta
                                      ? 'family.metaGuide'
                                      : 'family.autoGuide',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (meta) ...[
                      _LabeledSetting(
                        label: strings.text('family.metaPhoneId'),
                        child: TextFormField(
                          controller: _metaId,
                          keyboardType: TextInputType.number,
                          validator: (value) {
                            final id = value?.trim() ?? '';
                            return id.isEmpty || RegExp(r'^\d+$').hasMatch(id)
                                ? null
                                : strings.text('family.metaInvalidId');
                          },
                        ),
                      ),
                      _LabeledSetting(
                        label: strings.text('family.metaToken'),
                        child: TextFormField(
                          controller: _metaToken,
                          obscureText: !_showToken,
                          enableSuggestions: false,
                          autocorrect: false,
                          decoration: InputDecoration(
                            suffixIcon: IconButton(
                              tooltip: strings.text(
                                _showToken
                                    ? 'family.metaHideToken'
                                    : 'family.metaShowToken',
                              ),
                              icon: Icon(
                                _showToken
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () =>
                                  setState(() => _showToken = !_showToken),
                            ),
                          ),
                        ),
                      ),
                      _LabeledSetting(
                        label: strings.text('family.metaTemplate'),
                        child: TextFormField(controller: _metaTemplate),
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(strings.text('family.metaTemplateDetails')),
                        subtitle: Text(
                          strings.text('family.metaTemplateDetailsHelp'),
                        ),
                        value: _templateDetails,
                        onChanged: (value) =>
                            setState(() => _templateDetails = value ?? false),
                      ),
                    ],
                    if (_channel == WhatsAppChannel.callMeBot)
                      _LabeledSetting(
                        label: 'CallMeBot API key',
                        child: TextFormField(
                          controller: _apiKey,
                          obscureText: true,
                        ),
                      ),
                    if (_channel == WhatsAppChannel.webhook)
                      _LabeledSetting(
                        label: strings.text('family.autoWebhook'),
                        child: TextFormField(
                          controller: _webhook,
                          keyboardType: TextInputType.url,
                          validator: (value) {
                            final url = value?.trim() ?? '';
                            return url.isEmpty ||
                                    AutoEscalationSettings.validWebhook(url)
                                ? null
                                : strings.text('family.autoInvalidUrl');
                          },
                        ),
                      ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(strings.text('common.cancel')),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: _save,
                            child: Text(strings.text('common.save')),
                          ),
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
    );
  }
}

class _LabeledSetting extends StatelessWidget {
  const _LabeledSetting({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        Semantics(label: label, child: child),
      ],
    ),
  );
}
