import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../design/guftagu_host_theme.dart';
import 'call_client.dart';
import 'call_video_track.dart';

class CallRoom extends StatefulWidget {
  const CallRoom({
    required this.client,
    required this.call,
    this.host = false,
    super.key,
  });

  final CallClient client;
  final CallSession call;
  final bool host;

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
  bool _changingMute = false;
  String _status = 'Joining call…';
  bool get _isVideo => widget.call.service == 'video';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startup = _join();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _video?.setForeground(_foreground && _connected && !_closing);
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
    _video?.setForeground(_foreground);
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
    _video?.setForeground(_foreground && _connected);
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

  Future<void> _leave({required bool endCall, String? message}) async {
    if (_closing) return;
    setState(() => _closing = true);
    _video?.setForeground(false);
    await _closeRoom();
    if (endCall) {
      try {
        await widget.client.act(widget.call.id, 'end');
      } catch (_) {
        message = 'Left the room. The call could not be ended on the server.';
      }
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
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
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_closeRoom());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    final connection = _connection;
    final remoteUid = _remoteUid;
    final title = _isVideo ? 'Video call' : 'Audio call';
    final content = SafeArea(
      minimum: const EdgeInsets.all(16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_isVideo &&
                !_closing &&
                engine != null &&
                connection != null &&
                remoteUid != null)
              Flexible(
                child: AspectRatio(
                  aspectRatio: 3 / 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(widget.host ? 22 : 0),
                    child: AgoraVideoView(
                      controller: VideoViewController.remote(
                        rtcEngine: engine,
                        canvas: VideoCanvas(uid: remoteUid),
                        connection: connection,
                      ),
                    ),
                  ),
                ),
              ),
            if (!_isVideo || remoteUid == null)
              CircleAvatar(
                radius: widget.host ? 44 : 30,
                foregroundColor: widget.host ? guftaguTeal : null,
                backgroundColor: widget.host
                    ? guftaguMint
                    : Theme.of(context).colorScheme.primaryContainer,
                child: Icon(
                  _isVideo ? Icons.videocam_outlined : Icons.call_outlined,
                ),
              ),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                _status,
                textAlign: TextAlign.center,
                style: widget.host
                    ? Theme.of(context).textTheme.titleMedium
                          ?.copyWith(color: guftaguInk)
                    : null,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              style: widget.host
                  ? OutlinedButton.styleFrom(foregroundColor: guftaguTeal)
                  : null,
              onPressed: _joined && !_closing ? _toggleMute : null,
              icon: Icon(_muted ? Icons.mic_off : Icons.mic),
              label: Text(_muted ? 'Unmute' : 'Mute'),
            ),
            if (widget.host) const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: _closing ? null : () => _leave(endCall: true),
              icon: const Icon(Icons.call_end),
              label: const Text('End call'),
            ),
          ],
        ),
      ),
    );
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: widget.host
            ? guftaguHostAppBar(title, showBack: false)
            : AppBar(title: Text(title), automaticallyImplyLeading: false),
        body: widget.host
            ? DecoratedBox(
                decoration: const BoxDecoration(gradient: guftaguBackdrop),
                child: content,
              )
            : content,
      ),
    );
  }
}
