import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/alerts/wind_alert_repository.dart';

class _FakeWindAlertApi implements WindAlertApi {
  _FakeWindAlertApi({this.rows = const []});

  List<Map<String, dynamic>> rows;
  final List<Map<String, dynamic>> upserts = [];
  final List<String> deletes = [];

  @override
  Future<List<Map<String, dynamic>>> fetchAll(String userId) async => rows;

  @override
  Future<Map<String, dynamic>> upsert(Map<String, dynamic> row) async {
    upserts.add(row);
    return {...row, 'id': row['id'] ?? 'new-id'};
  }

  @override
  Future<void> delete(String id) async => deletes.add(id);
}

void main() {
  Map<String, dynamic> row({String id = 'a1', int minKn = 18, List<String> dirs = const []}) => {
    'id': id,
    'user_id': 'u1',
    'spot_id': 'spot-1',
    'min_kn': minKn,
    'max_kn': null,
    'dirs': dirs,
    'quiet_from': 22,
    'quiet_to': 7,
    'enabled': true,
    'last_notified_at': null,
    'spots': {'name': 'Lo Stagnone'},
  };

  test('fromRow legge lo spot annidato e le direzioni', () async {
    final WindAlertRepository repo = WindAlertRepository(
      _FakeWindAlertApi(rows: [row(dirs: const ['SSE', 'S'])]),
    );

    final List<WindAlert> alerts = await repo.all('u1');

    expect(alerts.single.id, 'a1');
    expect(alerts.single.spotName, 'Lo Stagnone');
    expect(alerts.single.minKn, 18);
    expect(alerts.single.dirs, ['SSE', 'S']);
    expect(alerts.single.enabled, isTrue);
  });

  test('save manda solo i campi scrivibili dal client', () async {
    final _FakeWindAlertApi api = _FakeWindAlertApi();
    final WindAlertRepository repo = WindAlertRepository(api);

    await repo.save(
      const WindAlert(
        id: null,
        userId: 'u1',
        spotId: 'spot-1',
        spotName: 'Lo Stagnone',
        minKn: 20,
        maxKn: 35,
        dirs: ['SSE'],
        quietFrom: 22,
        quietTo: 7,
        enabled: true,
        lastNotifiedAt: null,
      ),
    );

    final Map<String, dynamic> sent = api.upserts.single;
    expect(sent['user_id'], 'u1');
    expect(sent['spot_id'], 'spot-1');
    expect(sent['min_kn'], 20);
    expect(sent['max_kn'], 35);
    expect(sent['dirs'], ['SSE']);
    expect(sent['enabled'], isTrue);
    // `last_notified_at` è del server: il client non lo tocca mai.
    expect(sent.containsKey('last_notified_at'), isFalse);
    expect(sent.containsKey('spots'), isFalse);
  });

  test('forSpot ritorna null quando non esiste un alert su quello spot', () async {
    final WindAlertRepository repo = WindAlertRepository(_FakeWindAlertApi(rows: [row()]));
    expect(await repo.forSpot('u1', 'spot-2'), isNull);
    expect((await repo.forSpot('u1', 'spot-1'))?.id, 'a1');
  });
}
