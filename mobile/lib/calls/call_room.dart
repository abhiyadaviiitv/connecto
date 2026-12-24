import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'call_client.dart';
import 'call_video_track.dart';

class CallRoom extends StatefulWidget {
  const CallRoom({
    required this.client,
    required this.call,
    this.host = false,
    this.peerName,
    this.confirmVideo,
    super.key,
  });

  final CallClient client;
  final CallSession call;
  final bool host;
  final String? peerName;
  final Future<bool> Function(BuildContext)? confirmVideo;

  @override
  State<CallRoom> createState() => _CallRoomState();
}

class _CallRoomState extends State<CallRoom> with WidgetsBindingObserver {
  late final Future<void> _startup;
  RtcEngine? _engine;
  CallVideoTrack? _video;
  RtcConnection? _connection;
  int? _remoteUid;
  bool _foreground = true;
  bool _connected = false;
  Timer? _poll;
  Timer? _renewal;
  Timer? _expiry;
  Future<void>? _release;
  bool _checking = false;
  bool _joined = false;
  bool _closing = false;
  bool _muted = false;
  bool _speaker = false;
  bool _cameraOn = true;
  bool _switching = false;
  bool _changingCamera = false;
  Timer? _ticker;
  DateTime? _startedAt;
  bool _changingMute = false;
  String _status = 'Joining call…';
  bool get _isVideo => widget.call.service == 'video';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startup = _join();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _startedAt != null && !_closing) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _video?.setForeground(_foreground && _connected && !_closing && _cameraOn);
    if (_foreground && _poll != null) unawaited(_checkCall());
  }

  void _report(String status) {
    if (mounted && !_closing) setState(() => _status = status);
  }

  String get _roomStatus =>
      _remoteUid == null ? 'Waiting for the other participant…' : 'Connected';

  void _roomJoined(RtcConnection connection) {
    if (!mounted || _closing) return;
    _connected = true;
    _video?.setForeground(_foreground && _cameraOn);
    _video?.start();
    setState(() {
      _joined = true;
      _connection = connection;
      _status = _roomStatus;
    });
  }

  void _connectionChanged(ConnectionStateType state) {
    if (!mounted || _closing) return;
    _connected = state == ConnectionStateType.connectionStateConnected;
    _video?.setForeground(_foreground && _connected && _cameraOn);
    switch (state) {
      case ConnectionStateType.connectionStateReconnecting:
        _report('Reconnecting…');
      case ConnectionStateType.connectionStateConnected:
        if (_joined) _report(_roomStatus);
      case ConnectionStateType.connectionStateFailed:
        unawaited(
          _leave(endCall: false, message: 'The room connection failed.'),
        );
      default:
        break;
    }
  }

  Future<void> _join() async {
    try {
      if (_isVideo &&
          (kIsWeb || defaultTargetPlatform != TargetPlatform.android)) {
        _report('Masked video calls are available on Android.');
        return;
      }
      if (!await Permission.microphone.request().isGranted) {
        _report('Allow microphone access to join the call.');
        return;
      }
      if (_closing) return;
      if (_isVideo && !await Permission.camera.request().isGranted) {
        _report('Allow camera access to join the video call.');
        return;
      }
      final room = await widget.client.join(widget.call.id);
      if (_closing) return;
      final engine = _engine = createAgoraRtcEngine();
      await engine.initialize(RtcEngineContext(appId: room.appId));
      if (_closing) return;
      int? videoTrack;
      if (_isVideo) {
        final video = _video = CallVideoTrack(
          engine,
          () => _report('Masked video delivery was interrupted.'),
        );
        videoTrack = await video.prepare();
      }
      if (_closing) return;
      final peerUid = room.uid == 101 ? 102 : 101;
      engine.registerEventHandler(
        RtcEngineEventHandler(
          onJoinChannelSuccess: (connection, _) => _roomJoined(connection),
          onRejoinChannelSuccess: (connection, _) => _roomJoined(connection),
          onConnectionStateChanged: (_, state, _) => _connectionChanged(state),
          onUserJoined: (_, uid, _) {
            if (!mounted || _closing || uid != peerUid) return;
            setState(() {
              _remoteUid = uid;
              _startedAt ??= DateTime.now();
              if (_connected) _status = _roomStatus;
            });
          },
          onUserOffline: (_, uid, _) {
            if (!mounted || _closing || uid != peerUid) return;
            setState(() {
              _remoteUid = null;
              if (_connected) _status = 'The other participant left the room.';
            });
          },
          onError: (error, _) => _report('Agora error: ${error.name}.'),
        ),
      );
      await engine.joinChannel(
        token: room.token,
        channelId: room.channel,
        uid: room.uid,
        options: ChannelMediaOptions(
          channelProfile: ChannelProfileType.channelProfileCommunication,
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          publishMicrophoneTrack: true,
          publishCameraTrack: false,
          autoSubscribeAudio: true,
          autoSubscribeVideo: _isVideo,
          publishCustomVideoTrack: videoTrack != null,
          customVideoTrackId: videoTrack,
        ),
      );
      if (_closing) return;
      _scheduleRenewal(room);
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => _checkCall());
    } on CallFailure catch (error) {
      _report(error.message);
    } catch (_) {
      _report('Could not join the call.');
    }
  }

  void _scheduleRenewal(RoomCredentials room) {
    _renewal?.cancel();
    _expiry?.cancel();
    final remaining = room.expiresAt.difference(DateTime.now());
    _expiry = Timer(
      remaining,
      () => _leave(endCall: false, message: 'Room access expired.'),
    );
    if (remaining <= const Duration(seconds: 12)) return;
    _renewal = Timer(
      remaining - const Duration(seconds: 10),
      () => _renewRoom(room.expiresAt),
    );
  }

  Future<void> _renewRoom(DateTime expiresAt) async {
    if (_closing) return;
    try {
      final next = await widget.client.join(widget.call.id);
      if (_closing) return;
      await _engine?.renewToken(next.token);
      if (!_closing) _scheduleRenewal(next);
    } catch (_) {
      const retryDelay = Duration(seconds: 2);
      if (!_closing && expiresAt.difference(DateTime.now()) > retryDelay) {
        _renewal = Timer(retryDelay, () => _renewRoom(expiresAt));
      }
    }
  }

  Future<void> _checkCall() async {
    if (_checking || _closing) return;
    _checking = true;
    try {
      final call = await widget.client.getCall(widget.call.id);
      if (!call.active && !_closing) {
        await _leave(
          endCall: false,
          message: call.endReason == 'insufficient_balance'
              ? 'The call ended because the paid balance ran out.'
              : call.status == 'failed'
              ? 'The call timed out.'
              : 'The call ended.',
        );
      }
    } catch (_) {
      // Try again on the next poll if the backend is briefly unreachable.
    } finally {
      _checking = false;
    }
  }

  Future<void> _toggleMute() async {
    if (_changingMute || _closing) return;
    final engine = _engine;
    if (engine == null) return;
    _changingMute = true;
    try {
      await engine.muteLocalAudioStream(!_muted);
      if (mounted && !_closing) setState(() => _muted = !_muted);
    } catch (_) {
      _report('Could not change the microphone setting.');
    } finally {
      _changingMute = false;
    }
  }

  Future<void> _leave({
    required bool endCall,
    String? message,
    bool switchToVideo = false,
  }) async {
    if (_closing) return;
    setState(() => _closing = true);
    _video?.setForeground(false);
    await _closeRoom();
    if (endCall) {
      try {
        await widget.client.act(widget.call.id, 'end');
      } catch (_) {
        switchToVideo = false;
        message = 'Left the room. The call could not be ended on the server.';
      }
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop(switchToVideo);
    if (message != null)
      messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _closeRoom() => _release ??= _releaseRoom();

  Future<void> _releaseRoom() async {
    _poll?.cancel();
    _renewal?.cancel();
    _expiry?.cancel();
    await _startup;
    final engine = _engine;
    _engine = null;
    if (engine == null) return;
    try {
      await _video?.close();
    } catch (_) {
      // Release the room even when camera cleanup fails.
    }
    try {
      await engine.leaveChannel();
    } catch (_) {
      // Release also handles an engine that never joined.
    }
    try {
      await engine.release();
    } catch (_) {
      // The engine may already have been released by the platform.
    }
  }

  @override
  void dispose() {
    _closing = true;
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_closeRoom());
    super.dispose();
  }

  Future<void> _toggleSpeaker() async {
    final engine = _engine;
    if (engine == null || _closing) return;
    try {
      await engine.setEnableSpeakerphone(!_speaker);
      if (mounted && !_closing) setState(() => _speaker = !_speaker);
    } catch (_) {
      _report('Could not change the speaker setting.');
    }
  }

  Future<void> _toggleCamera() async {
    final engine = _engine;
    if (engine == null || _closing || _changingCamera) return;
    _changingCamera = true;
    try {
      await engine.muteLocalVideoStream(_cameraOn);
      if (!mounted || _closing) return;
      setState(() => _cameraOn = !_cameraOn);
      _video?.setForeground(_foreground && _connected && _cameraOn);
    } catch (_) {
      _report('Could not change the camera setting.');
    } finally {
      _changingCamera = false;
    }
  }

  Future<void> _requestVideo() async {
    final confirm = widget.confirmVideo;
    if (confirm == null || _switching || _closing) return;
    setState(() => _switching = true);
    try {
      if (await confirm(context) && mounted && !_closing) {
        if (!await Permission.camera.request().isGranted) {
          _report('Allow camera access to switch to video.');
          return;
        }
        if (!mounted || _closing) return;
        await _leave(endCall: true, switchToVideo: true);
      }
    } on CallFailure catch (error) {
      _report(error.message);
    } catch (_) {
      _report('Could not check the video rate. Try again.');
    } finally {
      if (mounted && !_closing) setState(() => _switching = false);
    }
  }

  String get _elapsed {
    final seconds = DateTime.now()
        .difference(_startedAt ?? DateTime.now())
        .inSeconds;
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _control(
    String label,
    IconData icon,
    VoidCallback? action, {
    bool end = false,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.filled(
        tooltip: label,
        style: IconButton.styleFrom(
          minimumSize: Size.square(end ? 68 : 54),
          backgroundColor: end
              ? const Color(0xFFC33D54)
              : const Color(0xDC29413F),
          foregroundColor: Colors.white,
        ),
        onPressed: action,
        icon: Icon(icon, size: end ? 30 : 23),
      ),
      const SizedBox(height: 6),
      Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    final connection = _connection;
    final uid = _remoteUid;
    final ready = _joined && !_closing;
    final hasRemoteVideo =
        _isVideo &&
        ready &&
        engine != null &&
        connection != null &&
        uid != null;
    final name = widget.peerName ?? (widget.host ? 'Customer' : 'Expert');
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF112729),
        body: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(-.35, -.45),
                  radius: 1.05,
                  colors: [
                    Color(0xFF31524D),
                    Color(0xFF112729),
                    Color(0xFF101C24),
                  ],
                ),
              ),
            ),
            if (hasRemoteVideo)
              AgoraVideoView(
                controller: VideoViewController.remote(
                  rtcEngine: engine,
                  canvas: VideoCanvas(uid: uid),
                  connection: connection,
                ),
              ),
            SafeArea(
              minimum: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: Chip(
                      backgroundColor: const Color(0xE0112729),
                      side: BorderSide.none,
                      label: Text(
                        _isVideo ? 'Video call' : 'Voice call',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                  Expanded(
                    child: hasRemoteVideo
                        ? const SizedBox.shrink()
                        : Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CircleAvatar(
                                  radius: 53,
                                  backgroundColor: Color(0xFFBCEADD),
                                  foregroundColor: Color(0xFF133A35),
                                  child: Icon(Icons.person_outline, size: 52),
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  name,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                  if (hasRemoteVideo && _cameraOn)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: SizedBox(
                          width: 88,
                          height: 122,
                          child: AgoraVideoView(
                            controller: VideoViewController(
                              rtcEngine: engine,
                              canvas: const VideoCanvas(
                                uid: 0,
                                sourceType: VideoSourceType.videoSourceCustom,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _status,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  if (_startedAt != null)
                    Text(
                      _elapsed,
                      style: const TextStyle(color: Color(0xFFBCEADD)),
                    ),
                  if (widget.confirmVideo != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFBCEADD),
                      ),
                      onPressed: ready && !_switching ? _requestVideo : null,
                      icon: const Icon(Icons.videocam_outlined),
                      label: Text(
                        _switching ? 'Checking video rate?' : 'Switch to video',
                      ),
                    ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      if (_isVideo)
                        _control(
                          _cameraOn ? 'Camera off' : 'Camera on',
                          _cameraOn ? Icons.videocam : Icons.videocam_off,
                          ready ? _toggleCamera : null,
                        )
                      else
                        _control(
                          'Speaker',
                          _speaker ? Icons.volume_up : Icons.hearing,
                          ready ? _toggleSpeaker : null,
                        ),
                      _control(
                        'End call',
                        Icons.call_end,
                        _closing ? null : () => _leave(endCall: true),
                        end: true,
                      ),
                      _control(
                        _muted ? 'Unmute' : 'Mute',
                        _muted ? Icons.mic_off : Icons.mic,
                        ready ? _toggleMute : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
