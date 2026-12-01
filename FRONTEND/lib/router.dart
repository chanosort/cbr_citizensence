import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' show Center, CircularProgressIndicator, Scaffold;
import 'package:flutter/widgets.dart'
    show BuildContext, ConnectionState, FadeTransition, FutureBuilder, Page, StatelessWidget, ValueKey, Widget;
import 'package:go_router/go_router.dart';

import 'core/constants.dart';
import 'core/web_loader.dart';
import 'providers/auth_provider.dart';
import 'screens/auth_otp_screens.dart';
import 'screens/complaint_detail_screen.dart';
import 'screens/complaints_list_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/flagged_complaints_screen.dart' deferred as flagged_lib;
import 'screens/login_screen.dart';
import 'screens/misc_screens.dart';
import 'screens/register_screen.dart';
import 'screens/reports_screen.dart' deferred as reports_lib;
import 'screens/settings_screen.dart' deferred as settings_lib;
import 'screens/splash_screen.dart';
import 'screens/submit_complaint_screen.dart';
import 'screens/users_offices_screen.dart' deferred as users_lib;

class _DeferredPage extends StatelessWidget {
  const _DeferredPage({required this.load, required this.builder});
  final Future<void> Function() load;
  final Widget Function() builder;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: load(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.done) {
          return builder();
        }
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      },
    );
  }
}

/// Helper to produce a zero-transition page without zoom/minimize-to-maximize effect.
Page<void> _noTransition(GoRouterState state, Widget child) =>
    NoTransitionPage<void>(key: state.pageKey, child: child);

Page<void> _fadeTransition(GoRouterState state, Widget child) =>
    CustomTransitionPage<void>(
      key: state.pageKey,
      transitionDuration: const Duration(milliseconds: 600),
      child: child,
      transitionsBuilder: (_, animation, __, c) =>
          FadeTransition(opacity: animation, child: c),
    );

/// Routes follow the Activity 6 navigation plan. The redirect is the client-side
/// guard; the Flask API still re-checks the JWT and role on every request.
GoRouter buildRouter(AuthProvider auth, {bool showSplash = true}) {
  var splashDone = !showSplash || (kIsWeb && isWebSplashSkipped());
  var justLeftSplash = false;

  Page<void> page(GoRouterState state, Widget child) {
    if (justLeftSplash) {
      justLeftSplash = false;
      return _fadeTransition(state, child);
    }
    return _noTransition(state, child);
  }

  // path -> the only role allowed to open it
  const roleOnly = {
    '/citizen/dashboard': UserRole.citizen,
    '/staff/dashboard': UserRole.staff,
    '/admin/dashboard': UserRole.admin,
    '/submit-complaint': UserRole.citizen,
    '/complaint-tracking': UserRole.citizen,
    '/complaint-review': UserRole.staff,
    '/admin/complaints': UserRole.admin,
    '/admin/flagged': UserRole.admin,
    '/reports-analytics': UserRole.admin,
    '/admin/users': UserRole.admin,
  };

  /// Auth-only pages that are accessible without being logged in.
  const publicPaths = {
    '/login',
    '/register',
    '/verify-email',
    '/forgot-password',
    '/reset-password',
  };

  return GoRouter(
    initialLocation: showSplash ? '/' : '/login',
    refreshListenable: auth,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      final user = auth.user;

      if (!splashDone) {
        if (loc == '/') return '/splash';
        if (loc == '/splash') return null;
        // Deep link or browser refresh on a non-root route: skip splash.
        splashDone = true;
      }

      if (loc == '/splash') {
        return user == null ? '/login' : user.role.home;
      }

      final onPublicPage = publicPaths.any((p) => loc == p || loc.startsWith('$p?') || loc.startsWith('$p/'));

      if (user == null) return onPublicPage ? null : '/login';
      // Logged-in users are redirected away from public auth pages
      if (onPublicPage || loc == '/') return user.role.home;

      final only = roleOnly[loc];
      if (only != null && only != user.role) return '/unauthorized';
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        pageBuilder: (c, s) => _noTransition(
          s,
          SplashScreen(
            onFinished: () {
              splashDone = true;
              justLeftSplash = true;
              final u = auth.user;
              c.go(u == null ? '/login' : u.role.home);
            },
          ),
        ),
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (c, s) => page(
          s,
          LoginScreen(
            justRegistered: s.uri.queryParameters['registered'] == '1',
            justVerified: s.uri.queryParameters['verified'] == '1',
            justReset: s.uri.queryParameters['reset'] == '1',
          ),
        ),
      ),
      GoRoute(
        path: '/register',
        pageBuilder: (c, s) => _noTransition(s, const RegisterScreen()),
      ),

      // ── OTP / password-reset routes ────────────────────────────────────
      GoRoute(
        path: '/verify-email',
        pageBuilder: (c, s) {
          final email = s.uri.queryParameters['email'] ?? '';
          return _noTransition(s, VerifyEmailScreen(email: email));
        },
      ),
      GoRoute(
        path: '/forgot-password',
        pageBuilder: (c, s) => _noTransition(s, const ForgotPasswordScreen()),
      ),
      GoRoute(
        path: '/reset-password',
        pageBuilder: (c, s) {
          final email = s.uri.queryParameters['email'] ?? '';
          final account = s.uri.queryParameters['account'];
          return _noTransition(s, ResetPasswordScreen(email: email, account: account));
        },
      ),

      // ── App screens ────────────────────────────────────────────────────
      GoRoute(
        path: '/citizen/dashboard',
        pageBuilder: (c, s) => page(s, const DashboardScreen()),
      ),
      GoRoute(
        path: '/staff/dashboard',
        pageBuilder: (c, s) => page(s, const DashboardScreen()),
      ),
      GoRoute(
        path: '/admin/dashboard',
        pageBuilder: (c, s) => page(s, const DashboardScreen()),
      ),
      GoRoute(
        path: '/submit-complaint',
        pageBuilder: (c, s) => _noTransition(s, const SubmitComplaintScreen()),
      ),
      for (final path in const ['/complaint-tracking', '/complaint-review', '/admin/complaints'])
        GoRoute(
          path: path,
          pageBuilder: (c, s) {
            final q = s.uri.queryParameters['q'] ?? '';
            return _noTransition(s, ComplaintsListScreen(key: ValueKey('$path|$q'), initialQuery: q));
          },
        ),
      GoRoute(
        path: '/complaints/:id',
        pageBuilder: (c, s) {
          final id = int.tryParse(s.pathParameters['id'] ?? '');
          if (id == null) return _noTransition(s, const UnauthorizedScreen());
          return _noTransition(s, ComplaintDetailScreen(key: ValueKey('complaint-$id'), id: id));
        },
      ),
      GoRoute(
        path: '/reports-analytics',
        pageBuilder: (c, s) => _noTransition(
          s,
          _DeferredPage(
            load: reports_lib.loadLibrary,
            builder: () => reports_lib.ReportsScreen(),
          ),
        ),
      ),
      GoRoute(
        path: '/admin/users',
        pageBuilder: (c, s) => _noTransition(
          s,
          _DeferredPage(
            load: users_lib.loadLibrary,
            builder: () => users_lib.UsersOfficesScreen(),
          ),
        ),
      ),
      GoRoute(
        path: '/admin/flagged',
        pageBuilder: (c, s) => _noTransition(
          s,
          _DeferredPage(
            load: flagged_lib.loadLibrary,
            builder: () => flagged_lib.FlaggedComplaintsScreen(),
          ),
        ),
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (c, s) => _noTransition(
          s,
          _DeferredPage(
            load: settings_lib.loadLibrary,
            builder: () => settings_lib.SettingsScreen(),
          ),
        ),
      ),
      GoRoute(
        path: '/unauthorized',
        pageBuilder: (c, s) => _noTransition(s, const UnauthorizedScreen()),
      ),
    ],
    errorPageBuilder: (c, s) => _noTransition(s, const UnauthorizedScreen()),
  );
}
