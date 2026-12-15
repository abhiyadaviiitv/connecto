import 'dart:async';
import 'dart:typed_data';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';

import '../rtc/masked_camera_source.dart';

class CallVideoTrack {
  CallVideoTrack(this._engine, this._onError);

  final RtcEngine _engine;
  final void Function() _onError;
  final _camera = MaskedCameraSource()..setForeground(false);
  final _clock = Stopwatch()..start();
  Timer? _timer;
  Future<void>? _pending;
  int? _trackId;
  Uint8List? _lastSent;
  int _sampleStartedAt = 0;
  int _framesSent = 0;

  Future<int> prepare() async {
    await _engine.enableVideo();
    await _engine.setVideoEncoderConfiguration(
      const VideoEncoderConfiguration(
        dimensions: VideoDimensions(width: maskedWidth, height: maskedHeight),
        frameRate: maskedFrameRate,
        orientationMode: OrientationMode.orientationModeFixedPortrait,
      ),
    );
    await _engine.getMediaEngine().setExternalVideoSource(
      enabled: true,
      useTexture: false,
    );
    final track = await _engine.createCustomVideoTrack();
    _trackId = track;
    await _camera.start();
    return track;
  }

  void start() {
    _timer ??= Timer.periodic(maskedFrameInterval, (_) {
      if (_pending != null) return;
      _pending = _pushFrame().whenComplete(() => _pending = null);
    });
  }

  void setForeground(bool enabled) => _camera.setForeground(enabled);

  Future<void> _pushFrame() async {
    final track = _trackId;
    if (track == null) return;
    final frame = _camera.outgoingFrame(connected: true);
    final fresh = !identical(frame, _lastSent);
    try {
      await _engine.getMediaEngine().pushVideoFrame(
        videoTrackId: track,
        frame: ExternalVideoFrame(
          type: VideoBufferType.videoBufferRawData,
          format: VideoPixelFormat.videoPixelI420,
          buffer: frame,
          stride: maskedWidth,
          height: maskedHeight,
          timestamp: _clock.elapsedMilliseconds,
        ),
      );
      _lastSent = frame;
      if (kDebugMode) {
        if (fresh) _framesSent++;
        final now = _clock.elapsedMilliseconds;
        final elapsed = now - _sampleStartedAt;
        if (elapsed >= 3000) {
          debugPrint(
            'Connecto masked video: ${(_framesSent * 1000 / elapsed).toStringAsFixed(1)} fresh FPS',
          );
          _framesSent = 0;
          _sampleStartedAt = now;
        }
      }
    } catch (_) {
      _onError();
    }
  }

  Future<void> close() async {
    _timer?.cancel();
    setForeground(false);
    try {
      await _pending;
      await _camera.close();
    } finally {
      final track = _trackId;
      _trackId = null;
      if (track != null) await _engine.destroyCustomVideoTrack(track);
    }
  }
}
