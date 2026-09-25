import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/database_provider.dart';
import '../theme/status_colors.dart';
import '../theme/tokens.dart';
import 'admin_dashboard_screen.dart';

/// Sign-in for MDRRMO staff. Passwords are checked against a bcrypt hash by the
/// database layer; this screen never keeps or shows one.
class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  final _formKey = GlobalKey<FormState>();

  bool _isLoading = false;
  bool _showPassword = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // main() already restored any saved session: skip straight to the
    // dashboard if there is one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.read<DatabaseProvider>().isLoggedIn) _openDashboard();
    });
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _openDashboard() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const AdminDashboardScreen()),
    );
  }

  Future<void> _signIn() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });
    HapticFeedback.selectionClick();

    final db = context.read<DatabaseProvider>();
    final ok = await db.login(_username.text.trim(), _password.text);
    if (!mounted) return;

    if (ok) {
      HapticFeedback.lightImpact();
      _openDashboard();
      return;
    }
    setState(() {
      _isLoading = false;
      // Only the wrong-password case is worth showing as it is; anything else
      // is a technical error the person cannot act on.
      _error = db.error == 'Invalid username or password'
          ? 'That username or password is not right.'
          : 'Could not sign in. Please try again.';
    });
    HapticFeedback.mediumImpact();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final blocked = StatusColors.of(context).tone(StatusTone.blocked);

    return Scaffold(
      appBar: AppBar(title: const Text('Admin sign in')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.admin_panel_settings_rounded,
                          size: 56, color: scheme.primary),
                      const SizedBox(height: Space.lg),
                      Semantics(
                        header: true,
                        child: Text(
                          'MDRRMO staff',
                          style: theme.textTheme.headlineSmall,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(
                        'Sign in to manage centers, roads and alarms.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: Space.xl),
                      TextFormField(
                        controller: _username,
                        enabled: !_isLoading,
                        autofocus: true,
                        keyboardType: TextInputType.text,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.username],
                        onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Enter your username'
                            : null,
                      ),
                      const SizedBox(height: Space.lg),
                      TextFormField(
                        controller: _password,
                        focusNode: _passwordFocus,
                        enabled: !_isLoading,
                        obscureText: !_showPassword,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        onFieldSubmitted: (_) => _signIn(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            tooltip: _showPassword
                                ? 'Hide password'
                                : 'Show password',
                            icon: Icon(_showPassword
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded),
                            onPressed: () =>
                                setState(() => _showPassword = !_showPassword),
                          ),
                        ),
                        validator: (v) => (v == null || v.isEmpty)
                            ? 'Enter your password'
                            : null,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: Space.lg),
                        Semantics(
                          liveRegion: true,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: blocked.background,
                              borderRadius: Radii.mdAll,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(Space.md),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.error_outline_rounded,
                                      color: blocked.foreground),
                                  const SizedBox(width: Space.md),
                                  Expanded(
                                    child: Text(
                                      _error!,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(color: blocked.foreground),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: Space.xl),
                      FilledButton(
                        onPressed: _isLoading ? null : _signIn,
                        child: _isLoading
                            ? SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: scheme.onPrimary,
                                ),
                              )
                            : const Text('Sign in'),
                      ),
                      // The starter account is a development convenience; a
                      // release build never shows it.
                      if (kDebugMode) ...[
                        const SizedBox(height: Space.lg),
                        Text(
                          'Debug build: the starter account is admin / admin123.',
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
