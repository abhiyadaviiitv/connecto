import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'masked_camera_source.dart';

const rtcProbeEnabled =
    kDebugMode &&
    bool.fromEnvironment('CONNECTO_RTC_PROBE', defaultValue: true);
const _appId = String.fromEnvironment('AGORA_APP_ID');
const _channel = String.fromEnvironment('AGORA_TEST_CHANNEL');
const _publisherUid = 101;
const _receiverUid = 102;
const _width = 320;
const _height = 240;

class VideoTrackProbe extends StatefulWidget {
  const VideoTrackProbe({super.key});

  @override
  State<VideoTrackProbe> createState() => _VideoTrackProbeState();
}

class _VideoTrackProbeState extends State<VideoTrackProbe>
    with WidgetsBindingObserver {
  final _token = TextEditingController();
  final _appIdInput = TextEditingController(text: _appId);
  final _channelInput = TextEditingController(
    text: _channel.isEmpty ? 'connecto-day3-test' : _channel,
  );
  final _clock = Stopwatch()..start();
  RtcEngine? _engine;
  Timer? _timer;
  Future<void>? _pendingFrame;
  Future<void>? _starting;
  Future<void>? _closing;
  Future<void>? _cameraStartup;
  MaskedCameraSource? _cameraSource;
  int? _trackId;
  String? _activeChannel;
  bool _remoteAvailable = false;
  bool _blocked = false;
  bool _useMask = defaultTargetPlatform == TargetPlatform.android && !kIsWeb;
  bool _foreground = true;
  bool _connected = false;
  double _remoteAspectRatio = 4 / 3;
  String _status = 'Choose a role to join the test channel.';

  void _report(String message) {
    if (mounted) setState(() => _status = message);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _cameraSource?.setForeground(_foreground && _connected);
    if (state == AppLifecycleState.paused && _cameraSource != null) {
      unawaited(_leave());
    }
  }

  Future<void> _startCamera(MaskedCameraSource source) async {
    try {
      await source.start();
      if (mounted && _closing == null) _report('Sending masked camera video.');
    } catch (_) {
      _report('Camera unavailable. The outgoing video is black.');
    }
  }

  void _start({required bool publish}) {
    if (_blocked || _engine != null) return;
    final token = _token.text.trim();
    final appId = _appIdInput.text.trim();
    final channel = _channelInput.text.trim();
    if (appId.isEmpty || channel.isEmpty || token.isEmpty) {
      _report(
        'Set the test App ID and channel, then enter a token for this role.',
      );
      return;
    }
    setState(() => _blocked = true);
    _activeChannel = channel;
    _starting = _join(
      publish: publish,
      mask: publish && _useMask,
      token: token,
      appId: appId,
      channel: channel,
    );
    unawaited(_finishStart());
  }

  Future<void> _finishStart() async {
    await _starting;
    if (mounted && _closing == null) setState(() => _blocked = false);
  }

  Future<void> _join({
    required bool publish,
    required bool mask,
    required String token,
    required String appId,
    required String channel,
  }) async {
    final engine = createAgoraRtcEngine();
    _engine = engine;
    try {
      _report('Joining test channel…');
      await engine.initialize(RtcEngineContext(appId: appId));
      if (!mounted) return;
      await engine.enableVideo();
      if (publish) {
        if (mask) {
          await engine.setVideoEncoderConfiguration(
            const VideoEncoderConfiguration(
              dimensions: VideoDimensions(
                width: maskedWidth,
                height: maskedHeight,
              ),
              frameRate: maskedFrameRate,
              orientationMode: OrientationMode.orientationModeFixedPortrait,
            ),
          );
        }
        await engine.getMediaEngine().setExternalVideoSource(
          enabled: true,
          useTexture: false,
        );
        _trackId = await engine.createCustomVideoTrack();
      }
      engine.registerEventHandler(
        RtcEngineEventHandler(
          onJoinChannelSuccess: (_, __) {
            if (!mounted || _closing != null) return;
            _connected = true;
            if (mask && _cameraSource == null) {
              final camera = MaskedCameraSource()..setForeground(_foreground);
              _cameraSource = camera;
              _report('Starting the camera. Outgoing video is black.');
              _cameraStartup = _startCamera(camera);
            } else if (!mask) {
              _report(
                publish ? 'Sending synthetic video.' : 'Waiting for sender.',
              );
            }
            if (publish) {
              _timer?.cancel();
              _timer = Timer.periodic(
                mask ? maskedFrameInterval : const Duration(milliseconds: 100),
                (_) {
                  if (_pendingFrame != null) return;
                  _pendingFrame = _publishFrame(engine).whenComplete(() {
                    _pendingFrame = null;
                  });
                },
              );
            }
          },
          onConnectionStateChanged: (_, state, __) {
            _connected = state == ConnectionStateType.connectionStateConnected;
            _cameraSource?.setForeground(_foreground && _connected);
          },
          onUserJoined: (_, uid, __) {
            if (!publish &&
                uid == _publisherUid &&
                mounted &&
                _closing == null) {
              setState(() {
                _remoteAvailable = true;
                _status = 'Sender joined. Check the received video.';
              });
            }
          },
          onUserOffline: (_, uid, __) {
            if (uid == _publisherUid && mounted && _closing == null) {
              setState(() {
                _remoteAvailable = false;
                _remoteAspectRatio = 4 / 3;
                _status = 'Sender left.';
              });
            }
          },
          onVideoSizeChanged: (_, __, uid, width, height, rotation) {
            if (publish ||
                uid != _publisherUid ||
                !mounted ||
                _closing != null ||
                width <= 0 ||
                height <= 0) {
              return;
            }
            final sideways = rotation == 90 || rotation == 270;
            final ratio = sideways ? height / width : width / height;
            if (ratio != _remoteAspectRatio) {
              setState(() => _remoteAspectRatio = ratio);
            }
          },
          onError: (error, _) => _report('Agora error: ${error.name}.'),
        ),
      );
      if (!mounted || _closing != null) return;
      await engine.joinChannel(
        token: token,
        channelId: channel,
        uid: publish ? _publisherUid : _receiverUid,
        options: ChannelMediaOptions(
          channelProfile: ChannelProfileType.channelProfileCommunication,
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          publishCameraTrack: false,
          publishMicrophoneTrack: false,
          enableAudioRecordingOrPlayout: false,
          autoSubscribeAudio: false,
          autoSubscribeVideo: !publish,
          publishCustomVideoTrack: publish,
          customVideoTrackId: _trackId,
        ),
      );
    } catch (_) {
      _report('Could not join. Check the App ID, channel, token, and network.');
    }
  }

  Future<void> _publishFrame(RtcEngine engine) async {
    final timestamp = _clock.elapsedMilliseconds;
    final camera = _cameraSource;
    final buffer =
        camera?.outgoingFrame(connected: _connected) ??
        _syntheticFrame(timestamp);
    try {
      await engine.getMediaEngine().pushVideoFrame(
        videoTrackId: _trackId!,
        frame: ExternalVideoFrame(
          type: VideoBufferType.videoBufferRawData,
          format: VideoPixelFormat.videoPixelI420,
          buffer: buffer,
          stride: camera == null ? _width : maskedWidth,
          height: camera == null ? _height : maskedHeight,
          timestamp: timestamp,
        ),
      );
    } catch (_) {
      _report('Frame delivery interrupted. Check the connection.');
    }
  }

  Uint8List _syntheticFrame(int timestamp) {
    final luminanceLength = _width * _height;
    final buffer = Uint8List(luminanceLength * 3 ~/ 2)
      ..fillRange(0, luminanceLength, 16)
      ..fillRange(luminanceLength, luminanceLength * 3 ~/ 2, 128);
    final left = timestamp ~/ 12 % (_width - 40);
    for (var row = 20; row < _height - 20; row++) {
      final offset = row * _width + left;
      buffer.fillRange(offset, offset + 40, 235);
    }
    return buffer;
  }

  Future<void> _leave() async {
    if (_closing != null) return;
    if (mounted) {
      setState(() {
        _blocked = true;
        _remoteAvailable = false;
        _remoteAspectRatio = 4 / 3;
      });
    }
    _closing = _release();
    await _closing;
    _closing = null;
    if (mounted) {
      setState(() {
        _blocked = false;
        _status = 'Left the test channel.';
      });
    }
  }

  Future<void> _release() async {
    _timer?.cancel();
    await _starting;
    await _pendingFrame;
    await _cameraStartup;
    final camera = _cameraSource;
    _cameraStartup = null;
    _cameraSource = null;
    _connected = false;
    try {
      await camera?.close();
    } catch (_) {
      _report('Camera shutdown failed.');
    }
    final engine = _engine;
    _engine = null;
    if (engine == null) return;
    try {
      await engine.leaveChannel();
      final trackId = _trackId;
      if (trackId != null) await engine.destroyCustomVideoTrack(trackId);
    } catch (_) {
      // Initialization or channel join may have failed.
    } finally {
      _trackId = null;
      try {
        await engine.release();
      } catch (_) {
        _report('Agora could not release the engine.');
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _token.dispose();
    _appIdInput.dispose();
    _channelInput.dispose();
    if (_closing == null) unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    return Scaffold(
      appBar: AppBar(title: const Text('Video track test')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _appIdInput,
            enabled: engine == null && !_blocked,
            decoration: const InputDecoration(labelText: 'Agora App ID'),
          ),
          TextField(
            controller: _channelInput,
            enabled: engine == null && !_blocked,
            decoration: const InputDecoration(labelText: 'Test channel'),
          ),
          TextField(
            controller: _token,
            enabled: engine == null && !_blocked,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Agora test token'),
          ),
          if (defaultTargetPlatform == TargetPlatform.android && !kIsWeb)
            SwitchListTile(
              title: const Text('Mask camera when sending'),
              value: _useMask,
              onChanged: engine == null && !_blocked
                  ? (value) => setState(() => _useMask = value)
                  : null,
            ),
          const SizedBox(height: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                onPressed: engine == null && !_blocked
                    ? () => _start(publish: true)
                    : null,
                child: const Text('Send · UID 101'),
              ),
              FilledButton(
                onPressed: engine == null && !_blocked
                    ? () => _start(publish: false)
                    : null,
                child: const Text('Receive · UID 102'),
              ),
              TextButton(
                onPressed: engine != null && !_blocked ? _leave : null,
                child: const Text('Leave'),
              ),
            ],
          ),
          Text(_status),
          if (_remoteAvailable && engine != null)
            AspectRatio(
              aspectRatio: _remoteAspectRatio,
              child: AgoraVideoView(
                controller: VideoViewController.remote(
                  rtcEngine: engine,
                  canvas: const VideoCanvas(
                    uid: _publisherUid,
                    renderMode: RenderModeType.renderModeFit,
                  ),
                  connection: RtcConnection(channelId: _activeChannel),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
