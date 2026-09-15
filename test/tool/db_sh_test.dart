// Test di contratto per tool/db.sh: gira lo script vero con stub di psql/
// supabase/pg_dump nel PATH (stessa idea di test/tool/import_spots_test.dart:
// niente rete, niente DB). Verifica che la password NON compaia in argv
// (N110: visibile in `ps`/history), che `.env` non venga eseguito come shell e
// che l'URL punti al connection pooler in session mode (E10.0-infra).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _kStub = r'''#!/bin/sh
echo "ARGV: $*"
echo "PGPASSWORD: ${PGPASSWORD:-unset}"
echo "HACK: ${HACK:-unset}"
''';

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('kite_db_sh_');
  });
  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  Future<ProcessResult> runDbSh(List<String> args, {String extraEnv = ''}) async {
    final File envFile = File('${tmp.path}/.env')
      ..writeAsStringSync(
        '# commento\n'
        'SUPABASE_PROJECT_REF=testref\n'
        'SUPABASE_DB_PASSWORD="s3cret-pw"\n'
        '$extraEnv'
        'HACK=\$(touch ${tmp.path}/pwned)\n',
      );
    final Directory bin = Directory('${tmp.path}/bin')..createSync();
    for (final String name in const ['psql', 'supabase', 'pg_dump', 'pg_restore']) {
      final File stub = File('${bin.path}/$name')..writeAsStringSync(_kStub);
      await Process.run('chmod', ['+x', stub.path]);
    }
    return Process.run(
      'bash',
      ['tool/db.sh', ...args],
      environment: <String, String>{
        'PATH': '${bin.path}:${Platform.environment['PATH']}',
        'KITE_ENV_FILE': envFile.path,
        'KITE_BACKUP_DIR': '${tmp.path}/backups',
        'HOME': tmp.path,
      },
    );
  }

  test('psql: URL senza password, password solo in PGPASSWORD', () async {
    final ProcessResult r = await runDbSh(['psql', '-c', 'select 1']);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    final String out = r.stdout.toString();
    expect(out, contains('ARGV: postgresql://postgres.testref@aws-0-eu-west-1.pooler.supabase.com:5432/postgres -c select 1'));
    expect(out, contains('PGPASSWORD: s3cret-pw'));
    expect(out, isNot(contains('s3cret-pw@')));
  });

  test('push: --db-url senza password', () async {
    final ProcessResult r = await runDbSh(['push']);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    expect(r.stdout.toString(), contains('ARGV: db push --db-url postgresql://postgres.testref@aws-0-eu-west-1.pooler.supabase.com:5432/postgres'));
    expect(r.stdout.toString(), isNot(contains('s3cret-pw@')));
  });

  test('.env non viene eseguito come shell: \$(...) resta letterale', () async {
    final ProcessResult r = await runDbSh(['psql', '-c', 'select 1']);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    expect(File('${tmp.path}/pwned').existsSync(), isFalse);
    expect(r.stdout.toString(), contains('HACK: \$(touch ${tmp.path}/pwned)'));
  });

  test('dump: pg_dump custom format in KITE_BACKUP_DIR, URL senza password', () async {
    final ProcessResult r = await runDbSh(['dump']);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    final String out = r.stdout.toString();
    expect(out, contains('ARGV: postgresql://postgres.testref@aws-0-eu-west-1.pooler.supabase.com:5432/postgres -Fc --no-owner --no-privileges -n public -n auth -f ${tmp.path}/backups/kite_'));
    expect(out, isNot(contains('s3cret-pw@')));
  });

  test('restore senza KITE_CONFIRM_RESTORE=yes si rifiuta', () async {
    final ProcessResult r = await runDbSh(['restore', '${tmp.path}/x.dump']);
    expect(r.exitCode, 1);
    expect(r.stderr.toString(), contains('KITE_CONFIRM_RESTORE=yes'));
  });

  test('SUPABASE_DB_REGION in .env cambia la regione del pooler', () async {
    final ProcessResult r = await runDbSh(
      ['psql', '-c', 'select 1'],
      extraEnv: 'SUPABASE_DB_REGION=us-east-1\n',
    );
    expect(r.exitCode, 0, reason: r.stderr.toString());
    expect(
      r.stdout.toString(),
      contains('ARGV: postgresql://postgres.testref@aws-0-us-east-1.pooler.supabase.com:5432/postgres'),
    );
  });

  test('SUPABASE_DB_HOST in .env sovrascrive l\'host per intero', () async {
    final ProcessResult r = await runDbSh(
      ['psql', '-c', 'select 1'],
      extraEnv: 'SUPABASE_DB_HOST=aws-1-eu-west-1.pooler.supabase.com\n',
    );
    expect(r.exitCode, 0, reason: r.stderr.toString());
    expect(
      r.stdout.toString(),
      contains('ARGV: postgresql://postgres.testref@aws-1-eu-west-1.pooler.supabase.com:5432/postgres'),
    );
  });

  test('comando sconosciuto elenca i comandi disponibili', () async {
    final ProcessResult r = await runDbSh(['nope']);
    expect(r.exitCode, 1);
    expect(r.stderr.toString(), contains('push | psql | test | dump | restore'));
  });
}
