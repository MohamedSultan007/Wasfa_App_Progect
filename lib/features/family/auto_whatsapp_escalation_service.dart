import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/storage/local_key_value_store.dart';
import '../../core/storage/account_store.dart';
import '../../core/utils/time_format.dart';
import '../../core/utils/bidi_text.dart';
import '../reminders/dose_tracking.dart';
import 'family_contacts_storage.dart';
import 'family_share_service.dart';

enum WhatsAppChannel { metaCloudApi, callMeBot, webhook }

class AutoEscalationSettings {
  const AutoEscalationSettings({
    this.enabled = false,
    this.thresholdMinutes = 90,
    this.apiKey = '',
    this.webhook = '',
    this.caregiverPhone = '',
    WhatsAppChannel? channel,
    this.metaPhoneNumberId = '',
    this.metaAccessToken = '',
    this.metaTemplateName = '',
    this.metaTemplateIncludesDoseDetails = false,
    // Keep the public channel parameter while supporting legacy provider inference.
    // ignore: prefer_initializing_formals
  }) : _channel = channel;

  final bool enabled;
  final int thresholdMinutes;
  final String apiKey;
  final String webhook;
  // A configured key or webhook belongs to the caregiver who activated it.
  final String caregiverPhone;

  final WhatsAppChannel? _channel;
  final String metaPhoneNumberId;
  final String metaAccessToken;
  final String metaTemplateName;
  final bool metaTemplateIncludesDoseDetails;

  // Existing configurations selected a channel by the presence of their URL/key.
  WhatsAppChannel get channel =>
      _channel ??
      (webhook.isNotEmpty
          ? WhatsAppChannel.webhook
          : apiKey.isNotEmpty
          ? WhatsAppChannel.callMeBot
          : WhatsAppChannel.metaCloudApi);

  static const _defaultMetaId = String.fromEnvironment(
    'META_WA_PHONE_NUMBER_ID',
  );
  static const _defaultMetaToken = String.fromEnvironment(
    'META_WA_ACCESS_TOKEN',
  );
  String get effectiveMetaId => metaPhoneNumberId.trim().isEmpty
      ? _defaultMetaId.trim()
      : metaPhoneNumberId.trim();
  String get effectiveMetaToken => metaAccessToken.trim().isEmpty
      ? _defaultMetaToken.trim()
      : metaAccessToken.trim();

  static const storageKey = 'wasfa.autoEscalation.v1';
  static const _tokenKey = 'wasfa.metaAccessToken.v1';
  static const _secureStorage = FlutterSecureStorage();
  static bool _usesSecureStorage(LocalKeyValueStore store) =>
      Platform.isAndroid && (store is SharedPreferencesLocalKeyValueStore ||
          (store is AccountStore && store.usesDeviceStorage));

  static String _secureKey(LocalKeyValueStore store) =>
      store is AccountStore ? '$_tokenKey.${store.namespace}' : _tokenKey;

  static Future<void> clearMetaToken(LocalKeyValueStore store) =>
      _usesSecureStorage(store)
          ? _secureStorage.delete(key: _secureKey(store))
          : store.remove(_tokenKey);

  static Future<AutoEscalationSettings> load(
    LocalKeyValueStore store, {
    bool includeMetaToken = true,
  }) async {
    final raw = await store.read(storageKey);
    if (raw == null) return const AutoEscalationSettings();
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return AutoEscalationSettings(
      enabled: json['enabled'] == true,
      thresholdMinutes: [60, 90, 120].contains(json['thresholdMinutes'])
          ? json['thresholdMinutes'] as int
          : 90,
      apiKey: json['apiKey'] as String? ?? '',
      webhook: json['webhook'] as String? ?? '',
      caregiverPhone: json['caregiverPhone'] as String? ?? '',
      channel: WhatsAppChannel.values
          .where((channel) => channel.name == json['channel'])
          .firstOrNull,
      metaPhoneNumberId: json['metaPhoneNumberId'] as String? ?? '',
      metaTemplateName: json['metaTemplateName'] as String? ?? '',
      metaTemplateIncludesDoseDetails:
          json['metaTemplateIncludesDoseDetails'] == true,
      metaAccessToken:
          (includeMetaToken && json['hasMetaAccessToken'] == true
              ? await (_usesSecureStorage(store)
                    ? _secureStorage.read(key: _secureKey(store))
                    : store.read(_tokenKey))
              : null) ??
          '',
    );
  }

  Future<void> save(LocalKeyValueStore store) async {
    final token = metaAccessToken.trim();
    final persistToken = token.isNotEmpty && token != _defaultMetaToken.trim();
    if (persistToken) {
      if (_usesSecureStorage(store)) {
        await _secureStorage.write(key: _secureKey(store), value: token);
      } else {
        await store.write(_tokenKey, token);
      }
    }
    await store.write(
      storageKey,
      jsonEncode({
        'enabled': enabled,
        'thresholdMinutes': thresholdMinutes,
        'apiKey': apiKey,
        'webhook': webhook,
        'caregiverPhone': caregiverPhone,
        'channel': channel.name,
        'metaPhoneNumberId': metaPhoneNumberId,
        'metaTemplateName': metaTemplateName,
        'metaTemplateIncludesDoseDetails': metaTemplateIncludesDoseDetails,
        'hasMetaAccessToken': persistToken,
      }),
    );
    if (!persistToken) await clearMetaToken(store);
  }

  static bool validWebhook(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasFragment;
  }

  bool canSend(FamilyContact? contact) {
    final phone = FamilyShareService.normalizeEgyptianMobile(
      contact?.phone ?? '',
    );
    return phone != null &&
        phone == FamilyShareService.normalizeEgyptianMobile(caregiverPhone) &&
        switch (channel) {
          WhatsAppChannel.metaCloudApi =>
            RegExp(r'^\d+$').hasMatch(effectiveMetaId) &&
                effectiveMetaToken.isNotEmpty,
          WhatsAppChannel.callMeBot => apiKey.trim().isNotEmpty,
          WhatsAppChannel.webhook => validWebhook(webhook),
        };
  }
}

enum AlertResult { pending, accepted, unconfirmed }

enum MetaAlertFailure {
  expiredToken,
  recipientNotAllowed,
  conversationClosed,
  network,
  rejected,
}

typedef _DispatchResult = ({
  bool accepted,
  String? messageId,
  MetaAlertFailure? failure,
  int? code,
});

class EscalationReceipt {
  const EscalationReceipt(
    this.result,
    this.caregiver,
    this.at, {
    this.channel,
    this.messageId,
    this.failure,
    this.providerCode,
  });
  final WhatsAppChannel? channel;
  final String? messageId;
  final MetaAlertFailure? failure;
  final int? providerCode;
  final AlertResult result;
  final String caregiver;
  final DateTime at;

  @override
  bool operator ==(Object other) =>
      other is EscalationReceipt &&
      other.result == result &&
      other.caregiver == caregiver &&
      other.at == at &&
      other.channel == channel &&
      other.messageId == messageId &&
      other.failure == failure &&
      other.providerCode == providerCode;

  @override
  int get hashCode => Object.hash(
    result,
    caregiver,
    at,
    channel,
    messageId,
    failure,
    providerCode,
  );

  String encode() => jsonEncode({
    'result': result.name,
    'caregiver': caregiver,
    'at': at.toIso8601String(),
    'channel': ?channel?.name,
    'messageId': ?messageId,
    'failure': ?failure?.name,
    'providerCode': ?providerCode,
  });

  factory EscalationReceipt.decode(String raw) {
    final value = jsonDecode(raw) as Map<String, dynamic>;
    return EscalationReceipt(
      AlertResult.values.byName(value['result'] as String),
      value['caregiver'] as String,
      DateTime.parse(value['at'] as String),
      channel: WhatsAppChannel.values
          .where((channel) => channel.name == value['channel'])
          .firstOrNull,
      messageId: value['messageId'] as String?,
      failure: MetaAlertFailure.values
          .where((failure) => failure.name == value['failure'])
          .firstOrNull,
      providerCode: value['providerCode'] as int?,
    );
  }

  String label(bool ar) {
    final time = ClockDisplay.dateTime(at, isArabic: ar);
    final name = isolateName(caregiver, isArabic: ar);
    if (channel == WhatsAppChannel.metaCloudApi &&
        result == AlertResult.accepted) {
      return ar
          ? 'قبلت Meta إرسال التنبيه إلى $name الساعة $time'
          : 'Meta accepted the alert to $name at $time';
    }
    if (failure case final reason?) {
      return switch (reason) {
        MetaAlertFailure.expiredToken =>
          ar
              ? 'رمز وصول Meta غير صالح أو انتهت صلاحيته. أنشئ رمزاً جديداً من لوحة Meta.'
              : 'The Meta access token is invalid or expired. Generate a new token in the Meta dashboard.',
        MetaAlertFailure.recipientNotAllowed =>
          ar ? 'أضف رقم المتابع إلى أرقام الاختبار المسموح بها في لوحة Meta.' : 'Add the caregiver’s number to the allowed test recipients in the Meta dashboard.',
        MetaAlertFailure.conversationClosed =>
          ar
              ? 'أُغلقت نافذة الـ 24 ساعة. اطلب من المتابع الرد على رسالة الاختبار أو استخدم قالباً معتمداً.'
              : 'The 24-hour window is closed. Ask the caregiver to reply to the test message or use an approved template.',
        MetaAlertFailure.network =>
          ar ? 'تعذّر الاتصال بـ Meta أو انتهت مهلة الطلب. تحقّق من الإنترنت.' : 'Could not connect to Meta or the request timed out. Check your internet connection.',
        MetaAlertFailure.rejected =>
          ar
              ? 'رفضت Meta طلب الإرسال${providerCode == null ? '' : ' (رمز $providerCode)'}. راجع إعدادات القناة.'
              : 'Meta rejected the request${providerCode == null ? '' : ' (code $providerCode)'}. Check the channel settings.',
      };
    }
    if (result == AlertResult.accepted) {
      return ar
          ? 'تم إرسال تنبيه تلقائي لـ $name الساعة $time'
          : 'Auto-alert sent to $name at $time';
    }
    return ar
        ? 'تأكيد الإرسال غير متاح. يمكنك التواصل مباشرة.'
        : 'Delivery unconfirmed. You can contact the caregiver directly.';
  }
}

class AutoWhatsAppEscalationService {
  AutoWhatsAppEscalationService({
    required this.store,
    http.Client? client,
    this.claimDirectory,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  final LocalKeyValueStore store;
  final http.Client _client;
  final bool _ownsClient;
  final Future<Directory> Function()? claimDirectory;
  static final _claims = <LocalKeyValueStore>{};

  void close() {
    if (_ownsClient) _client.close();
  }

  static String _key(String doseKey) =>
      'wasfa.sentEscalationIds.v1.${sha256.convert(utf8.encode(doseKey))}';

  Future<EscalationReceipt?> receipt(String doseKey) async {
    final value = await store.read(_key(doseKey));
    return value == null ? null : EscalationReceipt.decode(value);
  }

  Future<List<TodayDoseItem>> _claimBatch(
    Iterable<TodayDoseItem> eligible,
    EscalationReceipt pending,
  ) async {
    if (!_claims.add(store)) return const [];
    File? ownedLock;
    final claimed = <TodayDoseItem>[];
    try {
      // Claim the full set under one lock. Independent claims would let the
      // foreground and worker split one batch into two competing messages.
      if (claimDirectory != null ||
          store is SharedPreferencesLocalKeyValueStore ||
          (store is AccountStore && (store as AccountStore).usesDeviceStorage)) {
        final dir = await (claimDirectory ?? getTemporaryDirectory)();
        final lock = File('${dir.path}/wasfa.whatsapp-batch.lock');
        try {
          await lock.create(exclusive: true);
        } on PathExistsException {
          // A killed Android process can leave the short-lived claim lock behind.
          try {
            if (DateTime.now().difference(await lock.lastModified()) >
                const Duration(minutes: 2)) {
              await lock.delete();
            }
          } on PathNotFoundException {
            // Another engine finished before we checked the lock.
          }
          return const [];
        }
        ownedLock = lock;
      }

      final encoded = pending.encode();
      for (final dose in eligible) {
        final key = _key(dose.key);
        if (await store.read(key) != null) continue;
        await store.write(key, encoded);
        claimed.add(dose);
      }
      return claimed;
    } on Exception {
      // No request has been sent yet. Let a later check retry this claim.
      await Future.wait(claimed.map((dose) => store.remove(_key(dose.key))));
      rethrow;
    } finally {
      try {
        await ownedLock?.delete();
      } on PathNotFoundException {
        // Cache cleanup may remove the lock while the app is running.
      } finally {
        _claims.remove(store);
      }
    }
  }

  Future<void> evaluate({
    required AutoEscalationSettings settings,
    required FamilyContact? contact,
    required List<TodayDoseItem> doses,
    required String patientName,
    required String languageCode,
    required DateTime now,
  }) async {
    if (!settings.enabled || !settings.canSend(contact)) return;
    final recipient = contact!;
    final eligible = doses
        .where(
          (dose) =>
              dose.status == DoseStatus.overdue &&
              now.difference(dose.time).inMinutes >= settings.thresholdMinutes,
        )
        .toList();
    if (eligible.isEmpty) return;
    final claimed = await _claimBatch(
      eligible,
      EscalationReceipt(AlertResult.pending, recipient.name, now),
    );
    if (claimed.isEmpty) return;
    final keys = claimed.map((dose) => _key(dose.key)).toList()..sort();
    final requestId = keys.length == 1
        ? keys.single
        : _key('batch:${keys.join(',')}');
    if (!await _hasActiveAccount()) {
      await Future.wait(keys.map(store.remove));
      return;
    }
    final receipt = await _sendDoses(
      settings,
      recipient: recipient,
      doses: claimed,
      patientName: patientName,
      languageCode: languageCode,
      now: now,
      requestId: requestId,
    );
    final encoded = receipt.encode();
    await Future.wait(keys.map((key) => store.write(key, encoded)));
  }

  Future<EscalationReceipt?> sendTestDoses({
    required AutoEscalationSettings settings,
    required FamilyContact contact,
    required List<TodayDoseItem> doses,
    required String patientName,
    required String languageCode,
    required DateTime now,
    required bool demo,
  }) async {
    if (!settings.enabled || !settings.canSend(contact) || doses.isEmpty ||
        !await _hasActiveAccount()) {
      return null;
    }
    // Manual tests have a fresh request ID and never replace automatic receipts.
    final nonce = Random.secure().nextInt(1 << 32);
    return _sendDoses(
      settings,
      recipient: contact,
      doses: doses,
      patientName: patientName,
      languageCode: languageCode,
      now: now,
      requestId: _key('manual:${now.microsecondsSinceEpoch}:$nonce'),
      demo: demo,
      requireDoseDetails: true,
    );
  }

  Future<bool> _hasActiveAccount() async {
    final storage = store;
    return storage is! AccountStore ||
        await storage.root.read(activeAccountKey) == storage.uid;
  }

  Future<EscalationReceipt> _sendDoses(
    AutoEscalationSettings settings, {
    required FamilyContact recipient,
    required List<TodayDoseItem> doses,
    required String patientName,
    required String languageCode,
    required DateTime now,
    required String requestId,
    bool demo = false,
    bool requireDoseDetails = false,
  }) async {
    final message = FamilyShareService.overdueDoseMessage(
      patientName: patientName,
      doses: doses,
      languageCode: languageCode,
      now: now,
    );
    final prefix = !demo ? '' : languageCode == 'ar'
        ? 'محاكاة تجريبية من وصفة لعدم وجود جرعات متأخرة حالياً. '
        : 'Wasfa simulation. There are no overdue doses right now. ';
    final outcome = await _dispatch(
      settings,
      '$prefix$message',
      doseId: requestId,
      requireDoseDetails: requireDoseDetails || doses.length > 1,
    );
    return EscalationReceipt(
      outcome.accepted ? AlertResult.accepted : AlertResult.unconfirmed,
      recipient.name,
      now,
      channel: settings.channel,
      messageId: outcome.messageId,
      failure: outcome.failure,
      providerCode: outcome.code,
    );
  }

  Future<bool> testAlert(
    AutoEscalationSettings settings,
    FamilyContact? contact, {
    required bool isArabic,
  }) async {
    if (!settings.canSend(contact)) return false;
    return (await _dispatch(
      settings,
      isArabic ? 'رسالة اختبار من وصفة. تم إعداد تنبيهات المتابعة لهذا الرقم.' : 'Test message from Wasfa. Caregiver alerts are configured for this number.',
    )).accepted;
  }

  Future<_DispatchResult> _dispatch(
    AutoEscalationSettings settings,
    String message, {
    String? doseId,
    bool requireDoseDetails = false,
  }) async {
    final normalizedPhone = FamilyShareService.normalizeEgyptianMobile(
      settings.caregiverPhone,
    )!;
    if (settings.channel == WhatsAppChannel.metaCloudApi) {
      return _dispatchMeta(
        settings,
        normalizedPhone,
        message,
        requireDoseDetails: requireDoseDetails,
      );
    }
    final isWebhook = settings.channel == WhatsAppChannel.webhook;
    final phone = '+$normalizedPhone';
    final uri = isWebhook
        ? Uri.parse(settings.webhook)
        : Uri.https('api.callmebot.com', '/whatsapp.php', {
            'phone': phone,
            'text': message,
            'apikey': settings.apiKey,
          });
    final request = http.Request(isWebhook ? 'POST' : 'GET', uri)
      ..followRedirects = false;
    if (isWebhook) {
      request.headers['content-type'] = 'application/json; charset=utf-8';
      if (doseId != null) request.headers['idempotency-key'] = doseId;
      request.body = jsonEncode({
        'phone': phone,
        'text': message,
        'doseId': ?doseId,
      });
    }
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 12));
      final accepted =
          response.statusCode >= 200 &&
          response.statusCode < 300 &&
          (isWebhook ||
              !RegExp(
                r'\b(error|invalid|denied|failed|not authorized)\b',
                caseSensitive: false,
              ).hasMatch(response.body));
      return (accepted: accepted, messageId: null, failure: null, code: null);
    } on Exception {
      return (accepted: false, messageId: null, failure: null, code: null);
    }
  }

  Future<_DispatchResult> _dispatchMeta(
    AutoEscalationSettings settings,
    String phone,
    String message, {
    required bool requireDoseDetails,
  }) async {
    final template = requireDoseDetails && !settings.metaTemplateIncludesDoseDetails
        ? ''
        : settings.metaTemplateName.trim();
    final request =
        http.Request(
            'POST',
            Uri.https(
              'graph.facebook.com',
              '/v21.0/${settings.effectiveMetaId}/messages',
            ),
          )
          ..followRedirects = false
          ..headers['authorization'] = 'Bearer ${settings.effectiveMetaToken}'
          ..headers['content-type'] = 'application/json'
          ..body = jsonEncode({
            'messaging_product': 'whatsapp',
            'to': phone,
            if (template.isEmpty) ...{
              'type': 'text',
              'text': {'preview_url': false, 'body': message},
            } else ...{
              'type': 'template',
              'template': {
                'name': template,
                'language': {'code': 'en_US'},
                if (settings.metaTemplateIncludesDoseDetails)
                  'components': [
                    {
                      'type': 'body',
                      'parameters': [
                        {
                          'type': 'text',
                          'text': message.replaceAll(RegExp(r'\s+'), ' '),
                        },
                      ],
                    },
                  ],
              },
            },
          });
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
      final payload = _decodeObject(response.body);
      if (response.statusCode == 200 || response.statusCode == 201) {
        final messages = payload?['messages'];
        final first = messages is List ? messages.firstOrNull : null;
        final id = first is Map ? first['id'] : null;
        return (
          accepted: true,
          messageId: id is String ? id : null,
          failure: null,
          code: null,
        );
      }
      final error = payload?['error'];
      final rawCode = error is Map ? error['code'] : null;
      final code = int.tryParse(rawCode.toString());
      final providerMessage = error is Map ? error['message'] : null;
      // Keep provider text out of persisted receipts. It can include recipient data.
      final failure = switch ((response.statusCode, code)) {
        (401, _) || (_, 190) => MetaAlertFailure.expiredToken,
        (_, 131030) => MetaAlertFailure.recipientNotAllowed,
        (_, 131047) => MetaAlertFailure.conversationClosed,
        _
            when code == null &&
                providerMessage is String &&
                providerMessage.toLowerCase().contains('access token') =>
          MetaAlertFailure.expiredToken,
        _ => MetaAlertFailure.rejected,
      };
      return (
        accepted: false,
        messageId: null,
        failure: failure,
        code: code ?? response.statusCode,
      );
    } on Exception {
      return (
        accepted: false,
        messageId: null,
        failure: MetaAlertFailure.network,
        code: null,
      );
    }
  }

  Map<String, dynamic>? _decodeObject(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}
