import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../core/validators.dart';
import '../providers/auth_provider.dart';
import '../widgets/announcement_slideshow.dart';
import '../widgets/auth_layout.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.justRegistered = false, this.justVerified = false, this.justReset = false});
  final bool justRegistered;
  final bool justVerified;
  final bool justReset;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _email.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AuthProvider>().clearError();
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    // On success the router redirects to the dashboard for the detected role.
    await context.read<AuthProvider>().login(_email.text, _password.text);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return AuthLayout(
      child: AutofillGroup(
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const AnnouncementSlideshow(),
          Text('Welcome',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text('Log in to file or manage complaints.',
              style: TextStyle(color: context.mutedCol)),
          const SizedBox(height: 22),
          if (widget.justRegistered && auth.error == null) ...[
            const MessageBanner(message: 'Account created. Check your email for the verification code.', good: true),
            const SizedBox(height: 16),
          ],
          if (widget.justVerified && auth.error == null) ...[
            const MessageBanner(message: 'Email verified! You can now log in.', good: true),
            const SizedBox(height: 16),
          ],
          if (widget.justReset && auth.error == null) ...[
            const MessageBanner(message: 'Password reset successfully. You can now log in.', good: true),
            const SizedBox(height: 16),
          ],
          if (auth.sessionNotice != null && auth.error == null) ...[
            MessageBanner(message: auth.sessionNotice!),
            const SizedBox(height: 16),
          ],
          if (auth.error != null) ...[
            MessageBanner(message: auth.error!),
            const SizedBox(height: 16),
          ],
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.text,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Username or email address',
              hintText: 'Enter your username or email',
            ),
            validator: validateLoginAccount,
          ),
          RoleHint(email: _email.text),
          const SizedBox(height: 16),
          TextFormField(
            controller: _password,
            obscureText: _obscure,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => (auth.busy || auth.loginCooldownSeconds > 0) ? null : _submit(),
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Show password' : 'Hide password',
                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
            validator: validatePassword,
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: (auth.busy || auth.loginCooldownSeconds > 0) ? null : _submit,
            child: auth.busy
                ? const SizedBox(
                    width: 22, height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : Text(auth.loginCooldownSeconds > 0
                    ? 'Locked (${auth.loginCooldownSeconds}s)'
                    : 'Log in'),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => context.go('/forgot-password'),
              child: const Text('Forgot password?'),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('No account yet?', style: TextStyle(color: context.mutedCol)),
              const SizedBox(width: 4),
              TextButton(
                onPressed: () => context.go('/register'),
                child: const Text('Create an account'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const _HowItWorksSection(),
        ]),
      ),
    ),
    );
  }
}

class _HowItWorksSection extends StatelessWidget {
  const _HowItWorksSection();

  static const _steps = [
    (
      icon: Icons.edit_note_rounded,
      title: '1. Submit Complaint',
      desc: 'Report community issues in English, Tagalog, or Cebuano with optional photo proof.',
    ),
    (
      icon: Icons.auto_awesome_rounded,
      title: '2. AI Classification',
      desc: 'NLP automatically detects urgency, category, and the right city office.',
    ),
    (
      icon: Icons.support_agent_rounded,
      title: '3. Office Review',
      desc: 'Assigned Cabadbaran City staff receive, review, and act on your concern.',
    ),
    (
      icon: Icons.task_alt_rounded,
      title: '4. Resolution',
      desc: 'Track real-time status updates and rate the service once resolved.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.panelBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.info_outline_rounded, size: 18, color: context.accentCol),
            const SizedBox(width: 8),
            const Text('How it Works', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 12),
          for (var i = 0; i < _steps.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: context.cardBg,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: context.borderCol),
                  ),
                  child: Icon(_steps[i].icon, size: 17, color: context.accentCol),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_steps[i].title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 2),
                      Text(
                        _steps[i].desc,
                        style: TextStyle(color: context.mutedCol, fontSize: 12, height: 1.35),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
