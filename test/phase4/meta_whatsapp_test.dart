import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wasfa/core/ai/prescription_models.dart';
import 'package:wasfa/core/storage/local_key_value_store.dart';
import 'package:wasfa/features/family/auto_whatsapp_escalation_service.dart';
import 'package:wasfa/features/family/family_contacts_storage.dart';
import 'package:wasfa/features/reminders/dose_tracking.dart';

void main() {
  for (final template in ['', 'hello_world']) {
    test(
      'Meta sends ${template.isEmpty ? 'text' : 'template'} and stores the message ID',
      () async {
        final receipt = await _send(
          template: template,
          handler: (request) async {
            expect(request.method, 'POST');
            expect(
              request.url,
              Uri.parse('https://graph.facebook.com/v21.0/12345/messages'),
            );
            expect(request.headers['authorization'], 'Bearer test-token');
            expect(request.headers['content-type'], 'application/json');
            final payload = jsonDecode(request.body) as Map<String, dynamic>;
            expect(payload['messaging_product'], 'whatsapp');
            expect(payload['to'], '201120647421');
            if (template.isEmpty) {
              expect(payload['type'], 'text');
              final body = payload['text'] as Map<String, dynamic>;
              expect(body['body'], contains('Nora'));
              expect(body['preview_url'], false);
              expect(payload.containsKey('template'), isFalse);
            } else {
              expect(payload, {
                'messaging_product': 'whatsapp',
                'to': '201120647421',
                'type': 'template',
                'template': {
                  'name': 'hello_world',
                  'language': {'code': 'en_US'},
                },
              });
            }
            return http.Response(
              '{"messages":[{"id":"wamid.test"}]}',
              template.isEmpty ? 200 : 201,
            );
          },
        );
        expect(receipt.result, AlertResult.accepted);
        expect(receipt.messageId, 'wamid.test');
        expect(receipt.label(false), contains('Meta accepted'));
      },
    );
  }

  for (final (status, code, failure, explanation) in [
    (401, 0, MetaAlertFailure.expiredToken, 'expired'),
    (400, 190, MetaAlertFailure.expiredToken, 'expired'),
    (
      400,
      131030,
      MetaAlertFailure.recipientNotAllowed,
      'allowed test recipients',
    ),
    (400, 131047, MetaAlertFailure.conversationClosed, '24-hour'),
  ]) {
    test(
      'Meta shows a localized explanation for HTTP $status / code $code',
      () async {
        final receipt = await _send(
          handler: (_) async => http.Response(
            jsonEncode({
              'error': {'code': code, 'message': 'private provider response'},
            }),
            status,
          ),
        );
        expect(receipt.result, AlertResult.unconfirmed);
        expect(receipt.failure, failure);
        expect(receipt.providerCode, code);
        expect(receipt.label(false), contains(explanation));
        expect(receipt.label(true), matches(RegExp('[\u0600-\u06ff]')));
        expect(receipt.encode(), isNot(contains('private provider response')));
      },
    );
  }

  test('Meta distinguishes a timeout from an API rejection', () async {
    final receipt = await _send(
      handler: (_) async => throw TimeoutException('test'),
    );
    expect(receipt.failure, MetaAlertFailure.network);
    expect(receipt.label(false), contains('timed out'));
  });

  for (final (channel, template, includesDetails) in [
    (WhatsAppChannel.webhook, '', false),
    (WhatsAppChannel.callMeBot, '', false),
    (WhatsAppChannel.metaCloudApi, 'hello_world', false),
    (WhatsAppChannel.metaCloudApi, 'missed_doses', true),
  ]) {
    test('${channel.name} sends and records one batch ($template)', () async {
      final data = <String, String>{};
      final store = _Store(data);
      final otherEngine = _Store(data);
      final cache = await Directory.systemTemp.createTemp('wasfa-batch-test');
      addTearDown(() => cache.delete(recursive: true));
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response('{"messages":[{"id":"wamid.batch"}]}', 200);
      });
      addTearDown(client.close);
      const contact = FamilyContact(name: 'تجربة', phone: '01120647421');
      final now = DateTime(2026, 12, 11, 18, 37);
      final medicine = demoPrescription(languageCode: 'en').medicines.first;
      final doses = [
        for (final (name, hour, minute) in [
          ('Hibiotic', 15, 37),
          ('warfarin', 16, 0),
          ('Aspirin', 16, 30),
        ])
          TodayDoseItem(
            medicine: medicine.copyWith(brandName: name),
            time: DateTime(2026, 12, 11, hour, minute),
            key: 'batch-2026-12-11-$name',
            status: DoseStatus.overdue,
          ),
      ];
      final settings = AutoEscalationSettings(
        enabled: true,
        channel: channel,
        caregiverPhone: '201120647421',
        metaPhoneNumberId: '12345',
        metaAccessToken: 'test-token',
        metaTemplateName: template,
        metaTemplateIncludesDoseDetails: includesDetails,
        apiKey: 'mock-callmebot-key',
        webhook: 'https://example.test/notify',
      );
      Future<void> check(_Store storage) =>
          AutoWhatsAppEscalationService(
            store: storage,
            client: client,
            claimDirectory: () async => cache,
          ).evaluate(
            settings: settings,
            contact: contact,
            doses: doses,
            patientName: 'Nora',
            languageCode: 'en',
            now: now,
          );
      await Future.wait([check(store), check(otherEngine)]);
      await check(otherEngine);
      expect(requests, hasLength(1));
      final request = requests.single;

      String message;
      if (channel == WhatsAppChannel.callMeBot) {
        message = request.url.queryParameters['text']!;
      } else {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        if (channel == WhatsAppChannel.webhook) {
          message = payload['text'] as String;
        } else if (includesDetails) {
          expect(payload['type'], 'template');
          final template = payload['template'] as Map<String, dynamic>;
          final components = template['components'] as List<dynamic>;
          final body = components.single as Map<String, dynamic>;
          final parameters = body['parameters'] as List<dynamic>;
          final parameter = parameters.single as Map<String, dynamic>;
          message = parameter['text'] as String;
          expect(message, isNot(contains('\n')));
        } else {
          expect(payload['type'], 'text');
          message = (payload['text'] as Map<String, dynamic>)['body'] as String;
        }
      }
      expect(message, contains('Hibiotic — 3:37 PM (3h overdue)'));
      expect(message, contains('warfarin — 4:00 PM (2h 37m overdue)'));
      expect(message, contains('Aspirin — 4:30 PM (2h 7m overdue)'));

      final reopened = AutoWhatsAppEscalationService(
        store: store,
        client: client,
      );
      for (final dose in doses) {
        final receipt = await reopened.receipt(dose.key);
        expect(receipt?.result, AlertResult.accepted);
        if (channel == WhatsAppChannel.metaCloudApi) {
          expect(receipt?.messageId, 'wamid.batch');
        }
      }
    });
  }

  test(
    'saved settings retain the channel and legacy settings keep their provider',
    () async {
      final store = _Store();
      expect(
        (await AutoEscalationSettings.load(store)).channel,
        WhatsAppChannel.metaCloudApi,
      );
      await store.write(
        AutoEscalationSettings.storageKey,
        '{"apiKey":"fake-key"}',
      );
      expect(
        (await AutoEscalationSettings.load(store)).channel,
        WhatsAppChannel.callMeBot,
      );
      await store.write(
        AutoEscalationSettings.storageKey,
        '{"webhook":"https://example.test/notify"}',
      );
      expect(
        (await AutoEscalationSettings.load(store)).channel,
        WhatsAppChannel.webhook,
      );

      await const AutoEscalationSettings(
        channel: WhatsAppChannel.metaCloudApi,
        metaPhoneNumberId: '12345',
        metaAccessToken: 'test-token',
        metaTemplateName: 'hello_world',
        webhook: 'https://example.test/notify',
      ).save(store);
      final stored = await AutoEscalationSettings.load(store);
      expect(stored.channel, WhatsAppChannel.metaCloudApi);
      expect(stored.effectiveMetaToken, 'test-token');
      expect(stored.metaTemplateName, 'hello_world');
      expect(
        await store.read(AutoEscalationSettings.storageKey),
        isNot(contains('test-token')),
      );
    },
  );
}

Future<EscalationReceipt> _send({
  String template = '',
  required Future<http.Response> Function(http.Request) handler,
}) async {
  final client = MockClient(handler);
  addTearDown(client.close);
  final service = AutoWhatsAppEscalationService(
    store: _Store(),
    client: client,
  );
  final now = DateTime(2026, 12, 11, 11);
  final dose = TodayDoseItem(
    medicine: demoPrescription(languageCode: 'en').medicines.first,
    time: now.subtract(const Duration(hours: 2)),
    key: 'test-dose',
    status: DoseStatus.overdue,
  );
  await service.evaluate(
    settings: AutoEscalationSettings(
      enabled: true,
      channel: WhatsAppChannel.metaCloudApi,
      caregiverPhone: '0020 11 2064 7421',
      metaPhoneNumberId: '12345',
      metaAccessToken: 'test-token',
      metaTemplateName: template,
    ),
    contact: const FamilyContact(name: 'Caregiver', phone: '01120647421'),
    doses: [dose],
    patientName: 'Nora',
    languageCode: 'en',
    now: now,
  );
  return (await service.receipt(dose.key))!;
}

class _Store implements LocalKeyValueStore {
  _Store([Map<String, String>? data]) : _data = data ?? {};

  final Map<String, String> _data;

  @override
  Future<String?> read(String key) async => _data[key];
  @override
  Future<void> write(String key, String value) async => _data[key] = value;
  @override
  Future<void> remove(String key) async => _data.remove(key);
  @override
  Future<void> clearWasfaData() async => _data.clear();
}
