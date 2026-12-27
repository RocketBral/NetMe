import 'dart:convert';

import 'package:media_kit/media_kit.dart' hide Track;

import 'player_host.dart';
import 'subtitles.dart';

/// O que o motor de vídeo sabe sobre um arquivo.
class MediaInfo {
  const MediaInfo(
      {this.format = '',
      this.duration = Duration.zero,
      this.video = const [],
      this.audio = const [],
      this.subtitles = const []});

  /// O tipo do arquivo: MATROSKA, MP4...
  final String format;
  final Duration duration;
  final List<VideoTrackInfo> video;
  final List<AudioTrackInfo> audio;
  final List<MediaTrack> subtitles;

  bool get isEmpty => video.isEmpty && audio.isEmpty;

  /// Lê o que já está aberto em [mpv].
  static Future<MediaInfo> of(NativePlayer mpv) async {
    final raw = await mpv.getProperty('track-list');
    final seconds = double.tryParse(await mpv.getProperty('duration')) ?? 0;
    return MediaInfo.parse(
      raw.isEmpty ? const [] : jsonDecode(raw) as List,
      format: await mpv.getProperty('file-format'),
      seconds: seconds,
      gamma: await mpv.getProperty('video-params/gamma'),
    );
  }

  factory MediaInfo.parse(List tracks,
      {String format = '', double seconds = 0, String gamma = ''}) {
    Iterable<Map> of(String type) => tracks
        .cast<Map>()
        .where((t) => t['type'] == type && t['albumart'] != true && t['external'] != true);
    return MediaInfo(
      // "mov,mp4,m4a,3gp,3g2,mj2" é uma família: basta o nome conhecido.
      format: switch (format.split(',')) {
        final f when f.contains('mp4') => 'MP4',
        final f when f.contains('matroska') => 'Matroska (MKV)',
        final f => f.first.toUpperCase(),
      },
      duration: Duration(milliseconds: (seconds * 1000).round()),
      video: [
        for (final t in of('video'))
          VideoTrackInfo(
            codec: _codec(t),
            width: (t['demux-w'] as num?)?.toInt() ?? 0,
            height: (t['demux-h'] as num?)?.toInt() ?? 0,
            fps: (t['demux-fps'] as num?)?.toDouble() ?? 0,
            bitrate: _bitrate(t),
            hdr: switch (gamma) { 'pq' => 'HDR10', 'hlg' => 'HLG', _ => null },
          ),
      ],
      audio: [
        for (final t in of('audio'))
          AudioTrackInfo(
            MediaTrack.fromJson(t),
            codec: _codec(t),
            rate: (t['demux-samplerate'] as num?)?.toInt() ?? 0,
            bitrate: _bitrate(t),
          ),
      ],
      subtitles: [for (final t in of('sub')) MediaTrack.fromJson(t)],
    );
  }

  static int _bitrate(Map t) =>
      ((t['demux-bitrate'] ?? t['hls-bitrate']) as num?)?.toInt() ?? 0;

  static String _codec(Map t) => switch (t['codec']) {
        'h264' => 'H.264',
        'hevc' => 'H.265 (HEVC)',
        'av1' => 'AV1',
        'vp9' => 'VP9',
        'mpeg4' => 'MPEG-4',
        'mpeg2video' => 'MPEG-2',
        'eac3' => 'E-AC-3',
        'ac3' => 'AC-3',
        'truehd' => 'TrueHD',
        'vorbis' => 'Vorbis',
        'opus' => 'Opus',
        final String c => c.toUpperCase(),
        _ => '',
      };
}

class VideoTrackInfo {
  const VideoTrackInfo(
      {this.codec = '', this.width = 0, this.height = 0, this.fps = 0, this.bitrate = 0, this.hdr});
  final String codec;
  final int width;
  final int height;
  final double fps;
  final int bitrate;
  final String? hdr;
}

class AudioTrackInfo {
  const AudioTrackInfo(this.track, {this.codec = '', this.rate = 0, this.bitrate = 0});
  final MediaTrack track;
  final String codec;
  final int rate;
  final int bitrate;
}

/// Abre o arquivo só para ler, sem tela nem som.
Future<MediaInfo> readMedia(String path) async {
  MediaKit.ensureInitialized();
  final player = Player();
  try {
    final mpv = player.platform as NativePlayer;
    await mpv.setProperty('sub-auto', 'no');
    await player.open(Media(path), play: false);
    final limit = DateTime.now().add(const Duration(seconds: 12));
    while (DateTime.now().isBefore(limit)) {
      final count = int.tryParse(await mpv.getProperty('track-list/count')) ?? 0;
      if (count > 0 && plainPath(await mpv.getProperty('path')) == path) {
        // O tipo de cor só aparece depois do primeiro quadro.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return await MediaInfo.of(mpv);
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    return const MediaInfo();
  } finally {
    await player.dispose();
  }
}
