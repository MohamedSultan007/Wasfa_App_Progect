part of '../home_screen.dart';

class AccountInformationScreen extends StatefulWidget {
  const AccountInformationScreen({
    required this.authService,
    required this.initialProfile,
    required this.saveCareProfile,
    super.key,
  });

  final CareProfile initialProfile;
  final Future<void> Function(CareProfile) saveCareProfile;

  final AuthService authService;

  @override
  State<AccountInformationScreen> createState() =>
      _AccountInformationScreenState();
}

class _AccountInformationScreenState extends State<AccountInformationScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _allergiesController;
  late final TextEditingController _conditionsController;
  bool _initialized = false;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final user = widget.authService.currentUser;
    _nameController = TextEditingController(
      text: AppStrings.of(context)
          .displayName(user?.displayName, isGuest: user?.isGuest ?? true),
    );
    _emailController = TextEditingController(text: user?.email ?? '');
    _allergiesController = TextEditingController(
      text: widget.initialProfile.allergies,
    );
    _conditionsController = TextEditingController(
      text: widget.initialProfile.chronicConditions,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _allergiesController.dispose();
    _conditionsController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final oldEmail = widget.authService.currentUser?.email;
      final requested = _emailController.text.trim().toLowerCase();
      final verify =
          widget.authService.usesCloudAuth &&
          widget.authService.currentUser?.isGuest == false &&
          requested.isNotEmpty &&
          requested != oldEmail;
      await widget.authService.updateProfile(
        displayName: _nameController.text,
        email: _emailController.text,
      );
      await widget.saveCareProfile(
        CareProfile(
          allergies: _allergiesController.text.trim(),
          chronicConditions: _conditionsController.text.trim(),
          emergencyPhone: widget.initialProfile.emergencyPhone,
        ),
      );
      if (!mounted) return;
      showWasfaMessage(
        context,
        Text(
          AppStrings.of(
            context,
          ).text(verify ? 'auth.emailVerificationSent' : 'accountInfo.saved'),
        ),
      );
      Navigator.of(context).pop();
    } on AuthException catch (error) {
      final message = AppStrings.of(context).text('auth.${error.code}');
      showWasfaMessage(context, Text(message));
    } on Exception {
      if (mounted) {
        showWasfaMessage(
          context,
          Text(AppStrings.of(context).text('accountInfo.saveError')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(strings.text('accountInfo.title'))),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            children: [
              _AccountField(
                label: strings.text('accountInfo.name'),
                controller: _nameController,
                validator: (value) => value == null || value.trim().isEmpty
                    ? strings.text('auth.nameRequired')
                    : null,
              ),
              const SizedBox(height: 18),
              _AccountField(
                label: strings.text('accountInfo.email'),
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return null;
                  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                          .hasMatch(value.trim())
                      ? null
                      : strings.text('auth.emailInvalid');
                },
              ),
              const SizedBox(height: 18),
              _AccountField(
                label: strings.text('family.allergies'),
                controller: _allergiesController,
              ),
              const SizedBox(height: 18),
              _AccountField(
                label: strings.text('family.conditions'),
                controller: _conditionsController,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check_rounded),
                label: Text(strings.text('common.save')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountField extends StatelessWidget {
  const _AccountField({
    required this.label,
    required this.controller,
    this.keyboardType,
    this.validator,
  });

  final String label;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(color: colors.primary),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          validator: validator,
          decoration: const InputDecoration(filled: true),
        ),
      ],
    );
  }
}

class _FamilyMemberDialog extends StatefulWidget {
  const _FamilyMemberDialog({this.contact});

  final FamilyContact? contact;

  @override
  State<_FamilyMemberDialog> createState() => _FamilyMemberDialogState();
}

class _FamilyMemberDialogState extends State<_FamilyMemberDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  String _relationship = '';
  bool _isPrimary = false;

  @override
  void initState() {
    super.initState();
    final contact = widget.contact;
    if (contact == null) return;
    _nameController.text = contact.name;
    _phoneController.text = contact.phone;
    _relationship = contact.relationship;
    _isPrimary = contact.isPrimary;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final relationships = [
      strings.text('family.relationSon'),
      strings.text('family.relationDaughter'),
      strings.text('family.relationSpouse'),
      strings.text('family.relationDoctor'),
      strings.text('family.relationPharmacist'),
      strings.text('family.relationOther'),
    ];
    final selectedRelation = strings.relationship(_relationship);
    if (selectedRelation.isNotEmpty &&
        !relationships.contains(selectedRelation)) {
      relationships.add(selectedRelation);
    }
    return AlertDialog(
      title: Text(
        strings.text(widget.contact == null ? 'family.add' : 'family.edit'),
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: strings.text('family.name'),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? strings.text('family.nameRequired')
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: strings.text('family.phone'),
                ),
                validator: (value) =>
                    FamilyShareService.normalizeEgyptianMobile(value ?? '') ==
                        null
                    ? strings.text('family.phoneInvalid')
                    : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedRelation.isEmpty
                    ? null
                    : selectedRelation,
                decoration: InputDecoration(
                  labelText: strings.text('family.relationship'),
                ),
                items: [
                  for (final relation in relationships)
                    DropdownMenuItem(value: relation, child: Text(relation)),
                ],
                onChanged: (value) =>
                    setState(() => _relationship = value ?? ''),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _isPrimary,
                title: Text(strings.text('family.primary')),
                onChanged: (value) => setState(() => _isPrimary = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.text('common.cancel')),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              FamilyContact(
                name: _nameController.text.trim(),
                phone: _phoneController.text.trim(),
                relationship: _relationship,
                isPrimary: _isPrimary,
              ),
            );
          },
          child: Text(strings.text('family.save')),
        ),
      ],
    );
  }
}

class _CareProfileDialog extends StatefulWidget {
  const _CareProfileDialog({required this.initial});

  final CareProfile initial;

  @override
  State<_CareProfileDialog> createState() => _CareProfileDialogState();
}

class _CareProfileDialogState extends State<_CareProfileDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _allergiesController;
  late final TextEditingController _conditionsController;
  late final TextEditingController _emergencyPhoneController;

  @override
  void initState() {
    super.initState();
    _allergiesController = TextEditingController(
      text: widget.initial.allergies,
    );
    _conditionsController = TextEditingController(
      text: widget.initial.chronicConditions,
    );
    _emergencyPhoneController = TextEditingController(
      text: widget.initial.emergencyPhone,
    );
  }

  @override
  void dispose() {
    _allergiesController.dispose();
    _conditionsController.dispose();
    _emergencyPhoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return AlertDialog(
      title: Text(strings.text('family.editHealth')),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _allergiesController,
                decoration: InputDecoration(
                  labelText: strings.text('family.allergies'),
                ),
                maxLines: 2,
              ),
              TextFormField(
                controller: _conditionsController,
                decoration: InputDecoration(
                  labelText: strings.text('family.conditions'),
                ),
                maxLines: 2,
              ),
              TextFormField(
                controller: _emergencyPhoneController,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: strings.text('family.emergencyNumber'),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return null;
                  return FamilyShareService.normalizeEgyptianMobile(value) ==
                          null
                      ? strings.text('family.phoneInvalid')
                      : null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.text('common.cancel')),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              CareProfile(
                allergies: _allergiesController.text.trim(),
                chronicConditions: _conditionsController.text.trim(),
                emergencyPhone: _emergencyPhoneController.text.trim(),
              ),
            );
          },
          child: Text(strings.text('common.save')),
        ),
      ],
    );
  }
}
