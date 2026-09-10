import { assert, assertEquals } from 'jsr:@std/assert@1';
import {
  buildAlertMessage,
  compassLabel,
  dedupKey,
  dirMatches,
  findWindow,
  isQuietHour,
  type AlertRow,
  type ForecastHour,
} from './lib.ts';

const baseAlert: AlertRow = {
  alert_id: 'alert-1',
  user_id: 'user-1',
  spot_id: 'spot-1',
  spot_name: 'Lo Stagnone',
  lat: 37.86,
  lon: 12.46,
  min_kn: 18,
  max_kn: null,
  dirs: [],
  quiet_from: 22,
  quiet_to: 7,
};

function hour(localHour: number, windKn: number, dirDeg = 157): ForecastHour {
  const hh = String(localHour).padStart(2, '0');
  return {
    time: `2026-09-05T${hh}:00:00Z`,
    localTime: `2026-09-05T${hh}:00`,
    windKn,
    gustKn: windKn + 5,
    dirDeg,
  };
}

Deno.test('compassLabel: 16 settori, confini inclusi', () => {
  assertEquals(compassLabel(0), 'N');
  assertEquals(compassLabel(157), 'SSE');
  assertEquals(compassLabel(180), 'S');
  assertEquals(compassLabel(359), 'N');
});

Deno.test('dirMatches: lista vuota accetta tutto, altrimenti solo i settori scelti', () => {
  assert(dirMatches(157, []));
  assert(dirMatches(157, ['SSE', 'S']));
  assert(!dirMatches(0, ['SSE', 'S']));
});

Deno.test('isQuietHour: finestra che scavalca la mezzanotte', () => {
  assert(isQuietHour(23, 22, 7));
  assert(isQuietHour(3, 22, 7));
  assert(!isQuietHour(21, 22, 7));
  assert(!isQuietHour(7, 22, 7));
  // Finestra che non scavalca.
  assert(isQuietHour(13, 12, 15));
  assert(!isQuietHour(16, 12, 15));
});

Deno.test('findWindow: serve una corsa di almeno 2 ore sopra soglia', () => {
  const hours = [hour(12, 12), hour(13, 20), hour(14, 12), hour(15, 22), hour(16, 24), hour(17, 10)];
  const match = findWindow(hours, baseAlert, '2026-09-05T09:00:00Z');
  assert(match, 'la corsa 15-16 doveva essere trovata');
  assertEquals(match!.startLocal, '2026-09-05T15:00');
  assertEquals(match!.endLocal, '2026-09-05T17:00');
  assertEquals(match!.peakKn, 24);
  assertEquals(match!.dirLabel, 'SSE');
});

Deno.test('findWindow: niente sopra soglia -> null', () => {
  const hours = [hour(12, 10), hour(13, 11), hour(14, 9)];
  assertEquals(findWindow(hours, baseAlert, '2026-09-05T09:00:00Z'), null);
});

Deno.test('findWindow: max_kn esclude le raffiche fuori range', () => {
  const hours = [hour(12, 34), hour(13, 35)];
  const alert = { ...baseAlert, max_kn: 30 as number | null };
  assertEquals(findWindow(hours, alert, '2026-09-05T09:00:00Z'), null);
});

Deno.test('findWindow: la direzione sbagliata non conta', () => {
  const hours = [hour(12, 22, 0), hour(13, 23, 0)];
  const alert = { ...baseAlert, dirs: ['SSE'] };
  assertEquals(findWindow(hours, alert, '2026-09-05T09:00:00Z'), null);
});

Deno.test('findWindow: le ore già passate e quelle oltre l\'orizzonte non contano', () => {
  const past = [hour(6, 25), hour(7, 26)];
  assertEquals(findWindow(past, baseAlert, '2026-09-05T09:00:00Z'), null);

  const tooFar = [
    { ...hour(12, 25), time: '2026-09-06T12:00:00Z', localTime: '2026-09-06T12:00' },
    { ...hour(13, 26), time: '2026-09-06T13:00:00Z', localTime: '2026-09-06T13:00' },
  ];
  assertEquals(findWindow(tooFar, baseAlert, '2026-09-05T09:00:00Z'), null);
});

Deno.test('findWindow: una finestra che cade nelle ore di silenzio non genera nulla', () => {
  const hours = [hour(23, 25), { ...hour(23, 26), time: '2026-09-05T23:30:00Z', localTime: '2026-09-05T23:30' }];
  assertEquals(findWindow(hours, baseAlert, '2026-09-05T20:00:00Z'), null);
});

Deno.test('buildAlertMessage e dedupKey: testo reale, chiave stabile', () => {
  const hours = [hour(15, 22), hour(16, 24)];
  const match = findWindow(hours, baseAlert, '2026-09-05T09:00:00Z')!;
  const msg = buildAlertMessage('Lo Stagnone', match);
  assertEquals(msg.title, 'Vento a Lo Stagnone');
  assertEquals(msg.body, '22–24 kt da SSE dalle 15:00 alle 17:00');
  assertEquals(dedupKey('alert-1', match), 'alert-1:2026-09-05T15:00');
});
