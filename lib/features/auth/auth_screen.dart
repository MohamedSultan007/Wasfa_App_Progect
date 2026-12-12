import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_strings.dart';
import '../../widgets/wasfa_brand_mark.dart';
import '../../widgets/wasfa_pill_action_button.dart';
import 'auth_service.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    required this.authService,
    required this.onAuthenticated,
    super.key,
  });

  final AuthService authService;
  final FutureOr<void> Function() onAuthenticated;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isCreatingAccount = false;
  bool _isSubmitting = false;
  bool _obscurePassword = true;
  String? _errorKey;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSubmitting = true;
      _errorKey = null;
    });
    try {
      if (_isCreatingAccount) {
        await widget.authService.createAccount(
          name: _nameController.text,
          email: _emailController.text,
          password: _passwordController.text,
        );
      } else {
        await widget.authService.signIn(
          email: _emailController.text,
          password: _passwordController.text,
        );
      }
      if (mounted) await widget.onAuthenticated();
    } on AuthException catch (error) {
      if (mounted) setState(() => _errorKey = 'auth.${error.code}');
    } on Exception {
      if (mounted) setState(() => _errorKey = 'auth.unavailable');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _continueAsGuest() {
    final name = AppStrings.of(context).text('auth.guestName');
    return _continue(() => widget.authService.continueAsGuest(guestName: name));
  }

  Future<void> _continueWithGoogle() =>
      _continue(() => widget.authService.continueWithGoogle());

  Future<void> _continue(Future<WasfaUser> Function() authenticate) async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorKey = null;
    });
    try {
      await authenticate();
      if (mounted) await widget.onAuthenticated();
    } on AuthException catch (error) {
      if (mounted) setState(() => _errorKey = 'auth.${error.code}');
    } on Exception {
      if (mounted) setState(() => _errorKey = 'auth.unavailable');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: WasfaBrandMark(size: 132)),
            ),
            Center(
              child: Text(
                strings.text('auth.title'),
                style: theme.textTheme.headlineSmall,
              ),
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 488),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          strings.text('auth.description'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 18),
                        AnimatedSwitcher(
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeOutCubic,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SizeTransition(
                                  sizeFactor: animation,
                                  alignment: AlignmentDirectional.topCenter,
                                  child: child,
                                ),
                              ),
                          child: _isCreatingAccount
                              ? Padding(
                                  key: const ValueKey('signup-name'),
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: TextFormField(
                                    controller: _nameController,
                                    textInputAction: TextInputAction.next,
                                    autofillHints: const [AutofillHints.name],
                                    decoration: InputDecoration(
                                      labelText: strings.text('auth.name'),
                                    ),
                                    validator: (value) =>
                                        value == null || value.trim().isEmpty
                                        ? strings.text('auth.nameRequired')
                                        : null,
                                  ),
                                )
                              : const SizedBox(
                                  key: ValueKey('login-name-placeholder'),
                                ),
                        ),
                        TextFormField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.email],
                          decoration: InputDecoration(
                            labelText: strings.text('auth.email'),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return strings.text('auth.emailRequired');
                            }
                            if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                .hasMatch(value.trim())) {
                              return strings.text('auth.emailInvalid');
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          autofillHints: _isCreatingAccount
                              ? const [AutofillHints.newPassword]
                              : const [AutofillHints.password],
                          onFieldSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: strings.text('auth.password'),
                            suffixIcon: IconButton(
                              tooltip: strings.text(
                                _obscurePassword
                                    ? 'auth.showPassword'
                                    : 'auth.hidePassword',
                              ),
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return strings.text('auth.passwordRequired');
                            }
                            if (_isCreatingAccount && value.length < 6) {
                              return strings.text('auth.passwordShort');
                            }
                            return null;
                          },
                        ),
                        if (_errorKey case final error?) ...[
                          const SizedBox(height: 10),
                          Text(
                            strings.text(error),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: colors.error),
                          ),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 52,
                          child: WasfaPillActionButton(
                            key: ValueKey(
                              'auth-action-$_isSubmitting-$_isCreatingAccount',
                            ),
                            onPressed: _isSubmitting ? null : _submit,
                            label: strings.text(
                              _isSubmitting
                                  ? 'auth.working'
                                  : _isCreatingAccount
                                  ? 'auth.createAccount'
                                  : 'auth.login',
                            ),
                          ),
                        ),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            onPressed: () => setState(() {
                              _isCreatingAccount = !_isCreatingAccount;
                              _errorKey = null;
                            }),
                            child: AnimatedSwitcher(
                              duration: reduceMotion
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                              child: Text(
                                strings.text(
                                  _isCreatingAccount
                                      ? 'auth.switchToLogin'
                                      : 'auth.switchToSignup',
                                ),
                                key: ValueKey(_isCreatingAccount),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Divider(
                                color: colors.outlineVariant,
                                height: 1,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: Text(
                                strings.isArabic ? 'أو' : 'or',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            Expanded(
                              child: Divider(
                                color: colors.outlineVariant,
                                height: 1,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 52,
                          child: OutlinedButton(
                            onPressed: _isSubmitting
                                ? null
                                : () {
                                    HapticFeedback.selectionClick();
                                    _continueWithGoogle();
                                  },
                            style: OutlinedButton.styleFrom(
                              backgroundColor: colors.surface,
                              side: BorderSide(color: colors.outlineVariant),
                            ),
                            child: Text(strings.text('auth.google')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.scaffoldBackgroundColor,
            border: Border(top: BorderSide(color: colors.outlineVariant)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Center(
              heightFactor: 1,
              child: TextButton(
                onPressed: _isSubmitting
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        _continueAsGuest();
                      },
                child: Text(strings.text('auth.guest')),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
