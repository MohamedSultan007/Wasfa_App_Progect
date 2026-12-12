import 'dart:async';

import 'package:material_ui/material_ui.dart';

const _duration = Duration(seconds: 3);

void showWasfaMessage(BuildContext context, Widget content) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: _duration,
      content: _TimedMessage(key: UniqueKey(), child: content),
    ),
  );
}

// Tie the backup timer to the visible message so a replacement gets its own
// full duration, even if a previous message was dismissed early.
class _TimedMessage extends StatefulWidget {
  const _TimedMessage({required this.child, super.key});
  final Widget child;
  @override
  State<_TimedMessage> createState() => _TimedMessageState();
}

class _TimedMessageState extends State<_TimedMessage> {
  late final Timer _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer(_duration, () {
      if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
