import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import 'core/brand.dart';
import 'core/theme.dart';
import 'providers.dart';

/// [unavailable] means the phone itself has no fingerprint, face or PIN set.
enum AuthResult { ok, failed, unavailable }

typedef Authenticator = Future<AuthResult> Function(String reason);

final authenticatorProvider = Provider<Authenticator>((ref) {
  final auth = LocalAuthentication();
  return (reason) async {
    try {
      // The phone's own PIN or pattern stays available as a fallback.
      final ok = await auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
      return ok ? AuthResult.ok : AuthResult.failed;
    } on LocalAuthException catch (e) {
      return e.code == LocalAuthExceptionCode.noCredentialsSet
          ? AuthResult.unavailable
          : AuthResult.failed;
    }
  };
});

/// Covers the whole app until the owner unlocks it: on launch, and again after
/// it has been in the background for [grace].
class AppLock extends ConsumerStatefulWidget {
  const AppLock({super.key, required this.child});
  final Widget child;

  @visibleForTesting
  static Duration grace = const Duration(seconds: 30);

  @override
  ConsumerState<AppLock> createState() => _AppLockState();
}

class _AppLockState extends ConsumerState<AppLock> with WidgetsBindingObserver {
  bool _locked = true;
  bool _asking = false;
  bool _enabled = true;

  /// Hides the amounts from the recent-apps preview.
  bool _covered = false;
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lock();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _lock() async {
    final db = ref.read(dbProvider);
    try {
      _enabled = await db.isAppLockOn() && await db.isSetUp();
    } catch (_) {
      _enabled = false; // The database error screen has to stay reachable.
    }
    if (!mounted) return;
    if (_enabled) {
      await _ask();
    } else {
      setState(() => _locked = false);
    }
  }

  Future<void> _ask() async {
    if (_asking) return;
    setState(() => _asking = true);
    final result = await ref.read(authenticatorProvider)('Unlock $appName');
    if (!mounted) return;
    setState(() {
      _asking = false;
      _locked = result == AuthResult.failed;
      _leftAt = null;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_asking || _locked) return;
    if (state == AppLifecycleState.resumed) {
      final away = _leftAt == null ? Duration.zero : DateTime.now().difference(_leftAt!);
      _leftAt = null;
      setState(() {
        _covered = false;
        _locked = away >= AppLock.grace;
      });
      if (_locked) {
        FocusManager.instance.primaryFocus?.unfocus();
        _lock();
      }
      return;
    }
    if (state != AppLifecycleState.inactive) _leftAt ??= DateTime.now();
    _cover();
  }

  Future<void> _cover() async {
    // Read again: the switch in More may have changed since launch.
    final on = await ref.read(dbProvider).isAppLockOn();
    final away = WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
    if (mounted && on && away) setState(() => _covered = true);
  }

  @override
  Widget build(BuildContext context) {
    final hidden = _locked || _covered;
    return Stack(
      children: [
        ExcludeSemantics(
          excluding: hidden,
          child: IgnorePointer(ignoring: hidden, child: widget.child),
        ),
        if (hidden)
          Positioned.fill(
            child: _LockScreen(
              name: ref.watch(userNameProvider),
              onUnlock: _locked && _enabled && !_asking ? _ask : null,
            ),
          ),
      ],
    );
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.name, required this.onUnlock});
  final String name;
  final VoidCallback? onUnlock;

  @override
  Widget build(BuildContext context) =>
      AnnotatedRegion(value: systemBars(Brightness.dark), child: _content(context));

  Widget _content(BuildContext context) => Material(
    color: denim,
    child: SafeArea(
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox.square(dimension: 150, child: CustomPaint(painter: LogoPainter())),
            Text(
              appName,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 4),
            Text(name, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 40),
            // Keeps its space while the system prompt is open.
            Visibility.maintain(
              visible: onUnlock != null,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: powder, foregroundColor: denim),
                onPressed: onUnlock,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Unlock'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
