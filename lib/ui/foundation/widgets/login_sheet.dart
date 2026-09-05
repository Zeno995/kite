/// Sign-in bottom sheet + the `ensureSignedIn` gate every community screen
/// (T9 follow, T10 react/comment, T12 leaderboard "You") calls before an
/// action that needs an account. Lives with the sheet (not in `data/`)
/// because it's the one bit of UI orchestration screens actually import —
/// `import '.../foundation/widgets/login_sheet.dart'` is enough to get both.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../core/kite_log.dart';
import '../../../data/remote/auth_repository.dart';
import '../../../data/remote/supabase_providers.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_context.dart';

const String _kTitle = 'Accedi';
const String _kExplainer =
    'Serve un account per pubblicare e seguire altri rider — il tracking '
    'resta libero';

/// Data-honesty copy (global-constraints.md) for when
/// [supabaseClientProvider] is `null`. That is a compile-time fact (no
/// `--dart-define`), NOT a network state — the app has no reachability check
/// (A46), so the copy names the build, never "offline".
const String _kBackendMissingExplainer =
    'Accesso non disponibile: questa build è stata compilata senza backend. '
    'Il tracking resta libero.';

const String _kRetryMessage = 'Accesso non riuscito.';

/// `true` immediately if already signed in (no UI shown). Otherwise opens
/// [LoginSheet] and returns its outcome: `true` on a completed sign-in,
/// `false` on cancel, tap-outside dismiss, or offline. Never throws — every
/// sign-in failure is handled inside the sheet itself (silent no-op on user
/// cancel, SnackBar + retry on real failure); callers only ever see the
/// boolean "can I proceed now".
Future<bool> ensureSignedIn(BuildContext context, WidgetRef ref) async {
  if (ref.read(isSignedInProvider)) return true;
  final bool? signedIn = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => const LoginSheet(),
  );
  return signedIn ?? false;
}

/// Bottom sheet body. `pop(true)` on a completed sign-in; every other exit
/// (barrier tap, swipe-down, offline with no button to press) leaves the
/// route result `null`, which [ensureSignedIn] reads as `false`.
class LoginSheet extends ConsumerStatefulWidget {
  const LoginSheet({super.key});

  @override
  ConsumerState<LoginSheet> createState() => _LoginSheetState();
}

class _LoginSheetState extends ConsumerState<LoginSheet> {
  bool _submitting = false;

  Future<void> _signInWithApple(AuthRepository repo) async {
    setState(() => _submitting = true);
    try {
      await repo.signInWithApple();
      if (!mounted) return;
      Navigator.of(context).pop(true);
      return;
    } on SignInWithAppleAuthorizationException catch (error) {
      // User-initiated cancel = silent no-op (no SnackBar) per the task
      // contract; any other Apple-side authorization failure still surfaces
      // the retry SnackBar below.
      if (error.code != AuthorizationErrorCode.canceled) {
        _showRetry(repo);
      }
    } catch (e, st) {
      // Covers AuthException (Supabase-side rejection) and
      // AuthRepositoryException (missing identity token) alike — both are
      // "real" failures from the user's point of view.
      KiteLog.w('auth', 'sign in with Apple fallito lato Supabase', error: e, stackTrace: st);
      _showRetry(repo);
    }
    if (mounted) setState(() => _submitting = false);
  }

  void _showRetry(AuthRepository repo) {
    if (!mounted) return;
    final KiteColors colors = context.kiteColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            _kRetryMessage,
            style: KiteText.note(color: colors.textPrimary),
          ),
          backgroundColor: colors.bgRaised,
          action: SnackBarAction(
            label: 'RIPROVA',
            textColor: colors.signal,
            onPressed: () => _signInWithApple(repo),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final AuthRepository? repo = ref.watch(authRepositoryProvider);
    final bool backendMissing = repo == null;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_kTitle, style: KiteText.titleSm(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              backendMissing ? _kBackendMissingExplainer : _kExplainer,
              style: KiteText.body(color: colors.textSecondary),
            ),
            if (!backendMissing) ...[
              const SizedBox(height: KiteSpacing.s5),
              // Apple mandates the literal black/white of these two HIG
              // styles for this exact button graphic (not our app's token
              // palette — token substitutes here would violate the HIG this
              // button exists to satisfy); everything *around* it (sheet
              // background, text, spacing, radius) still comes from
              // KiteColors/KiteSpacing/KiteRadii like every other surface.
              SizedBox(
                height: 48,
                child: Opacity(
                  opacity: _submitting ? 0.6 : 1,
                  child: SignInWithAppleButton(
                    // Nullable onPressed disables the button's own tap
                    // handling while a request is in flight — no separate
                    // IgnorePointer needed.
                    onPressed: _submitting
                        ? null
                        : () => _signInWithApple(repo),
                    style: isDark
                        ? SignInWithAppleButtonStyle.black
                        : SignInWithAppleButtonStyle.whiteOutlined,
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
