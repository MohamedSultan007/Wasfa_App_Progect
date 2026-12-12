import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_strings.dart';
import '../../theme/wasfa_theme.dart';
import '../../widgets/app_preferences_actions.dart';
import '../../widgets/large_action_button.dart';

typedef PrescriptionImageSelection = ({File? image, String? errorKey});

Future<PrescriptionImageSelection> pickPrescriptionImage(
  ImagePicker picker,
  ImageSource source,
) async {
  try {
    final image = await picker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1600,
      maxHeight: 1600,
    );
    return (image: image == null ? null : File(image.path), errorKey: null);
  } on MissingPluginException {
    return (image: null, errorKey: 'scan.pickerError');
  } on PlatformException {
    return (image: null, errorKey: 'scan.pickerError');
  } on FileSystemException {
    return (image: null, errorKey: 'scan.fileError');
  }
}

class ScanScreen extends StatefulWidget {
  const ScanScreen({
    required this.onReadRequested,
    required this.onTryExample,
    this.imagePicker,
    this.pendingSelection,
    super.key,
  });

  final ValueChanged<File> onReadRequested;
  final VoidCallback onTryExample;
  final ImagePicker? imagePicker;
  // A home-screen tap can start a picker before this route is built.
  final Future<PrescriptionImageSelection>? pendingSelection;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  late final ImagePicker _imagePicker = widget.imagePicker ?? ImagePicker();
  File? _selectedImage;
  String? _pickerErrorKey;
  bool _isPickerActive = false;

  @override
  void initState() {
    super.initState();
    if (widget.pendingSelection case final selection?) {
      _receiveSelection(selection);
    }
  }

  void _pickImage(ImageSource source) {
    if (_isPickerActive) return;
    setState(() => _pickerErrorKey = null);
    _receiveSelection(pickPrescriptionImage(_imagePicker, source));
  }

  Future<void> _receiveSelection(Future<PrescriptionImageSelection> selection) async {
    _isPickerActive = true;
    try {
      final result = await selection;
      if (!mounted) return;
      setState(() {
        _selectedImage = result.image ?? _selectedImage;
        _pickerErrorKey = result.errorKey;
      });
    } finally {
      _isPickerActive = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.text('scan.title')),
        actions: [
          AppPreferencesActions(
            onOpenSettings: () => Navigator.of(context).pushNamed('/settings'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    children: [
                      Text(
                        strings.text('scan.headline'),
                        style: theme.textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        strings.text('scan.instructions'),
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 24),
                      if (_selectedImage == null) ...[
                        LargeActionButton(
                          label: strings.text('scan.camera'),
                          icon: Icons.photo_camera_outlined,
                          onPressed: () => _pickImage(ImageSource.camera),
                        ),
                        const SizedBox(height: 16),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 72),
                          child: OutlinedButton.icon(
                            onPressed: () => _pickImage(ImageSource.gallery),
                            icon: const Icon(
                              Icons.photo_library_outlined,
                              size: 28,
                            ),
                            label: Text(strings.text('scan.gallery')),
                          ),
                        ),
                      ] else ...[
                        Semantics(
                          label: strings.text('scan.preview'),
                          image: true,
                          child: Container(
                            height: 280,
                            decoration: BoxDecoration(
                              color: colors.surface,
                              border: Border.all(
                                color: colors.outline,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Image.file(
                              _selectedImage!,
                              fit: BoxFit.contain,
                              errorBuilder: (context, error, stackTrace) =>
                                  Center(
                                    child: Text(
                                      strings.text('scan.imageError'),
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodyLarge,
                                    ),
                                  ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        LargeActionButton(
                          label: strings.text('scan.read'),
                          icon: Icons.document_scanner_outlined,
                          onPressed: () =>
                              widget.onReadRequested(_selectedImage!),
                        ),
                        const SizedBox(height: 16),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 72),
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                setState(() => _selectedImage = null),
                            icon: const Icon(Icons.refresh_rounded, size: 28),
                            label: Text(strings.text('scan.retake')),
                          ),
                        ),
                      ],
                      if (_pickerErrorKey case final errorKey?) ...[
                        const SizedBox(height: 16),
                        _MessageCard(
                          icon: Icons.error_outline,
                          message: strings.text(errorKey),
                          isWarning: true,
                        ),
                      ],
                      const SizedBox(height: 24),
                      _MessageCard(
                        icon: Icons.medical_information_outlined,
                        message: strings.text('scan.disclaimer'),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 64),
                    child: SizedBox(
                      width: double.infinity,
                      child: TextButton.icon(
                        onPressed: widget.onTryExample,
                        icon: const Icon(Icons.visibility_outlined, size: 26),
                        label: Text(strings.text('scan.example')),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.message,
    this.isWarning = false,
  });

  final IconData icon;
  final String message;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semanticColors = theme.extension<WasfaSemanticColors>()!;
    final color = isWarning
        ? theme.colorScheme.errorContainer
        : semanticColors.warningContainer;
    final foreground = isWarning
        ? theme.colorScheme.onErrorContainer
        : semanticColors.onWarningContainer;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: theme.colorScheme.outline, width: 1.5),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 28, color: foreground),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyLarge?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
