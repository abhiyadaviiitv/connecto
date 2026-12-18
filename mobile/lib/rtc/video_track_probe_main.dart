import 'package:flutter/material.dart';

import 'video_track_probe.dart';

void main() {
  if (!rtcProbeEnabled) {
    throw UnsupportedError('The video track probe requires a debug build.');
  }
  runApp(const MaterialApp(home: VideoTrackProbe()));
}
