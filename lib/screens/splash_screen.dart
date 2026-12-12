import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app/app_strings.dart';
import '../widgets/wasfa_brand_mark.dart';
import '../theme/wasfa_theme.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({required this.destination, super.key});

  final Future<String> Function() destination;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _isLoading = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openNext());
    });
  }

  Future<void> _openNext() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    try {
      final destination = await widget.destination();
      if (mounted) Navigator.of(context).pushReplacementNamed(destination);
    } on Exception {
      if (mounted) setState(() => _hasError = true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = WasfaPalette.of(context).inkPrimary;
    final strings = AppStrings.of(context);
    return Scaffold(
      backgroundColor: WasfaPalette.of(context).canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const WasfaBrandMark(size: 168),
                const SizedBox(height: 6),
                Text(
                  strings.isArabic
                      ? 'روشتّتك ببساطة'
                      : 'Your Prescription, Made Clear',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: ink, fontSize: 16),
                ),
                if (_hasError) ...[
                  const SizedBox(height: 20),
                  Text(
                    strings.text('storage.restoreError'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: ink),
                  ),
                  TextButton(
                    onPressed: _openNext,
                    child: Text(strings.text('common.retry')),
                  ),
                ] else if (_isLoading) ...[
                  const SizedBox(height: 20),
                  SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(color: ink),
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
