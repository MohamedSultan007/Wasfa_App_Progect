import 'package:wasfa/widgets/wasfa_message.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app/app_strings.dart';
import '../core/voice/voice_assistant_service.dart';
import '../core/voice/gemini_tts_service.dart';

class VoiceReadButton extends StatelessWidget {
  const VoiceReadButton({
    required this.service,
    required this.cardId,
    required this.text,
    required this.languageCode,
    required this.slowerForLargeText,
    this.compact = false,
    super.key,
  }) : _buildText = null;

  const VoiceReadButton.lazy({
    required this.service,
    required this.cardId,
    required this._buildText,
    required this.languageCode,
    required this.slowerForLargeText,
    this.compact = false,
    super.key,
  }) : text = '';

  final VoiceAssistantService service;
  final bool compact;
  final String cardId;
  final String text;
  final String Function()? _buildText;
  final String languageCode;
  final bool slowerForLargeText;

  Future<void> _toggle(BuildContext context, bool isCurrent) async {
    try {
      if (isCurrent) {
        await service.stop();
      } else {
        await service.speak(
          cardId: cardId,
          text: _buildText?.call() ?? text,
          languageCode: languageCode,
          slowerForLargeText: slowerForLargeText,
        );
      }
    } catch (error) {
      final messageKey = switch (error) {
        GeminiTtsException(:final failure) => switch (failure) {
          GeminiTtsFailure.network => 'voice.network',
          GeminiTtsFailure.missingKey => 'voice.missingKey',
          GeminiTtsFailure.quota => 'voice.quota',
          GeminiTtsFailure.server => 'voice.server',
          GeminiTtsFailure.other => 'voice.error',
        },
        SocketException() || TimeoutException() => 'voice.network',
        _ => 'voice.error',
      };
      if (context.mounted) {
        showWasfaMessage(
          context,
          Text(AppStrings.of(context).text(messageKey)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        final isCurrent = service.isSpeaking && service.currentCardId == cardId;
        final isLoading = isCurrent && service.isLoadingAudio;
        if (compact) {
          return IconButton.filledTonal(
            tooltip: strings.text(isCurrent ? 'voice.stop' : 'voice.speak'),
            onPressed: () => _toggle(context, isCurrent),
            icon: isLoading
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    isCurrent ? Icons.stop_rounded : Icons.volume_up_outlined,
                    size: 20,
                  ),
          );
        }
        return OutlinedButton.icon(
          onPressed: () => _toggle(context, isCurrent),
          icon: isLoading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  isCurrent
                      ? Icons.stop_circle_outlined
                      : Icons.volume_up_outlined,
                  size: 20,
                ),
          label: Text(
            strings.text(
              isLoading
                  ? 'voice.loading'
                  : isCurrent
                  ? 'voice.stop'
                  : 'voice.speak',
            ),
          ),
        );
      },
    );
  }
}
