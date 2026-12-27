import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'library.dart';
import 'models.dart';

class SeasonAlert {
  const SeasonAlert(this.key, this.title, this.season, this.released);
  final String key;
  final Work title;
  final Season season;
  final bool released;

  String get heading => released
      ? '${title.meta.title}: temporada ${season.number} estreou'
      : '${title.meta.title} vai voltar';
  String get body {
    final d = season.airDate!;
    final date = '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    return released
        ? 'Você já tinha terminado as anteriores. Bora?'
        : 'A temporada ${season.number} estreia em $date.';
  }
}

/// Temporadas novas de séries cujas temporadas anteriores você terminou.
List<SeasonAlert> seasonAlerts(Iterable<Work> titles, DateTime now) {
  final out = <SeasonAlert>[];
  for (final t in titles) {
    if (!t.meta.isTv || t.entry.dropped || t.watches.isEmpty) continue;
    // Temporadas anteriores ao cadastro são catálogo antigo, não novidade.
    final added = DateTime.fromMillisecondsSinceEpoch(t.entry.addedAt)
        .subtract(const Duration(days: 1));
    var previousDone = true;
    var hasPrevious = false;
    for (final s in t.meta.regular) {
      final air = s.airDate;
      if (hasPrevious && previousDone && air != null && air.isAfter(added)) {
        final released = !air.isAfter(now);
        final started = s.episodes.any((e) => t.timesSeen(s.number, e.number) > 0);
        if (!started) {
          out.add(SeasonAlert('${released ? 'rel' : 'ann'}:${t.id}:${s.number}', t, s, released));
        }
      }
      final aired = s.aired(now).toList();
      if (aired.isEmpty) break;
      hasPrevious = true;
      previousDone = previousDone && aired.every((e) => t.timesSeen(s.number, e.number) > 0);
    }
  }
  return out;
}

class Alerts {
  static final _plugin = FlutterLocalNotificationsPlugin();

  static Future<void> init() => _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
          windows: WindowsInitializationSettings(
            appName: 'NetMe',
            appUserModelId: 'br.netme.netme',
            guid: '6f2b1c3e-8d5a-4f0b-9c77-2a1e5d40b8c6',
          ),
        ),
      );

  static Future<void> askPermission() async {
    if (!Platform.isAndroid) return;
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  static Future<void> _show(String key, String title, String body) => _plugin.show(
        id: key.hashCode & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('temporadas', 'Novidades das suas séries',
              channelDescription: 'Temporadas novas e retrospectiva do ano'),
          windows: WindowsNotificationDetails(),
        ),
      );

  /// Cada aviso aparece uma única vez neste aparelho.
  static Future<void> check(Library lib) async {
    if (lib.store.local('notify') == '0') return;
    final now = DateTime.now();
    for (final a in seasonAlerts(lib.openTitles, now)) {
      await _once(lib, a.key, a.heading, a.body);
    }
    if (now.month == 12 && now.day >= 20) {
      final seen = lib.openTitles.any((t) => t.watches.any((w) => w.at?.year == now.year));
      if (seen) {
        await _once(lib, 'recap:${now.year}', 'Sua retrospectiva ${now.year} está pronta',
            'Veja como foi seu ano em Relatórios.');
      }
    }
  }

  static Future<void> _once(Library lib, String key, String title, String body) async {
    final flag = 'notified:$key';
    if (lib.store.local(flag) != null) return;
    try {
      await _show(key, title, body);
    } on Exception {
      return; // sem permissão: tenta de novo na próxima checagem
    }
    await lib.store.setLocal(flag, now());
  }

  static String now() => DateTime.now().toIso8601String();
}
