/// Versione/build reali dal bundle (`CFBundleShortVersionString` /
/// `CFBundleVersion`), mai una costante scritta a mano (N173).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// `'v1.0.0 (3)'`. Errore/plugin assente → il provider va in `error` e la UI
/// mostra `—` (mai un numero inventato).
final appVersionLabelProvider = FutureProvider<String>((ref) async {
  final PackageInfo info = await PackageInfo.fromPlatform();
  return 'v${info.version} (${info.buildNumber})';
});
