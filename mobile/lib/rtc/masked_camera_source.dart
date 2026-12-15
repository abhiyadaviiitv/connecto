import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/services.dart' show DeviceOrientation, MethodChannel;
import 'package:google_mlkit_commons/google_mlkit_commons.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart'
    show Face, FaceDetector, FaceDetectorOptions, FaceDetectorMode;

const maskedWidth = 360;
const maskedHeight = 480;
const maskedFrameRate = 15;
const maskedFrameInterval = Duration(milliseconds: 66);
const _lumaLength = maskedWidth * maskedHeight;
const _chromaLength = _lumaLength ~/ 4;
const _backgroundBlurRadius = 22;
const _fallbackBlurRadius = 52;
const _segmentation = MethodChannel('connecto/head_segmentation');

Uint8List _opaqueFrame() => Uint8List(_lumaLength * 3 ~/ 2)
  ..fillRange(0, _lumaLength, 16)
  ..fillRange(_lumaLength, _lumaLength * 3 ~/ 2, 128);

class MaskedCameraSource {
  final _detector = FaceDetector(
    options: FaceDetectorOptions(performanceMode: FaceDetectorMode.fast),
  );
  final _clock = Stopwatch()..start();
  final _blank = _opaqueFrame();
  CameraController? _camera;
  Future<void>? _inference;
  Future<(Isolate, SendPort)>? _compositor;
  Uint8List? _processed;
  int _processedAt = 0;
  int _generation = 0;
  bool _foreground = true;
  bool _closed = false;
  int _captured = 0;
  int _completed = 0;
  int _suppressed = 0;
  int _lastReport = 0;
  int _segmentMs = 0;
  int _composeMs = 0;

  Future<void> start() async {
    final cameras = await availableCameras();
    final front = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.front,
    );
    final camera = CameraController(
      front,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    _camera = camera;
    await camera.initialize();
    await camera.lockCaptureOrientation(DeviceOrientation.portraitUp);
    await camera.startImageStream((image) {
      if (_foreground) _captured++;
      if (_closed || !_foreground || _inference != null) return;
      _inference = _process(
        image,
        front.sensorOrientation,
        _generation,
      ).whenComplete(() => _inference = null);
    });
  }

  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    _processed = null;
    _generation++;
    _lastReport = _clock.elapsedMilliseconds;
    _captured = _completed = _suppressed = _segmentMs = _composeMs = 0;
  }

  Uint8List outgoingFrame({required bool connected}) {
    if (_foreground && connected) _reportPerformance();
    if (!_foreground ||
        !connected ||
        _clock.elapsedMilliseconds - _processedAt > 1500) {
      return _blank;
    }
    return _processed ?? _blank;
  }

  Future<void> _process(CameraImage image, int rotation, int generation) async {
    try {
      final upright = _uprightColorFrame(image, rotation);
      // ML Kit needs NV21. The detector uses luminance with neutral chroma.
      final detectionInput = _opaqueFrame()..setRange(0, _lumaLength, upright);
      final facesFuture = _detector
          .processImage(
            InputImage.fromBytes(
              bytes: detectionInput,
              metadata: InputImageMetadata(
                size: const Size(maskedWidth * 1.0, maskedHeight * 1.0),
                rotation: InputImageRotation.rotation0deg,
                format: InputImageFormat.nv21,
                bytesPerRow: maskedWidth,
              ),
            ),
          )
          .catchError((Object _) => <Face>[]);
      final inferenceStarted = _clock.elapsedMilliseconds;
      final mask = await _segment(upright);
      final faces = await facesFuture;
      if (_closed || !_foreground || generation != _generation) return;
      _segmentMs = _clock.elapsedMilliseconds - inferenceStarted;
      final anchor = faces.length == 1
          ? faces.single.boundingBox
          : mask?.faceBounds();
      final visible = faces.length <= 1 && anchor != null
          ? mask?.visiblePixels(anchor)
          : null;
      // A single missed mask should not interrupt a healthy outgoing stream.
      // Multiple detected faces require an immediate full-frame blur.
      if (visible == null &&
          faces.length <= 1 &&
          _processed != null &&
          _clock.elapsedMilliseconds - _processedAt < 500) {
        _suppressed++;
        return;
      }
      final composeStarted = _clock.elapsedMilliseconds;
      final (_, worker) = await (_compositor ??= _startCompositor());
      final reply = ReceivePort();
      final Uint8List frame;
      try {
        worker.send((
          TransferableTypedData.fromList([upright]),
          visible == null ? null : TransferableTypedData.fromList([visible]),
          reply.sendPort,
        ));
        final result = await reply.first.timeout(
          const Duration(milliseconds: 750),
        );
        frame = (result as TransferableTypedData).materialize().asUint8List();
      } finally {
        reply.close();
      }
      if (_closed || !_foreground || generation != _generation) return;
      _composeMs = _clock.elapsedMilliseconds - composeStarted;
      _processed = frame;
      _processedAt = _clock.elapsedMilliseconds;
      _completed++;
    } catch (_) {
      // Keep the last processed frame until it expires.
    }
  }

  void _reportPerformance() {
    if (!kDebugMode) return;
    final now = _clock.elapsedMilliseconds;
    if (now - _lastReport < 3000) return;
    debugPrint(
      'Connecto mask pipeline: captured=$_captured processed=$_completed '
      'held=$_suppressed inferenceMs=$_segmentMs composeMs=$_composeMs',
    );
    _lastReport = now;
    _captured = _completed = _suppressed = 0;
  }

  Future<void> close() async {
    _closed = true;
    setForeground(false);
    try {
      await _camera?.dispose();
    } finally {
      await _inference;
      final compositor = _compositor;
      if (compositor != null) {
        try {
          final (isolate, _) = await compositor;
          isolate.kill(priority: Isolate.immediate);
        } catch (_) {
          // The worker may have failed to start.
        }
      }
      await _detector.close();
      await _segmentation.invokeMethod<void>('close');
    }
  }
}

Uint8List _uprightColorFrame(CameraImage image, int rotation) {
  if (image.format.group != ImageFormatGroup.yuv420 ||
      image.planes.length != 3 ||
      !const [0, 90, 180, 270].contains(rotation)) {
    throw const FormatException('Unsupported camera frame layout');
  }
  final [luma, u, v] = image.planes;
  final width = image.width;
  final height = image.height;
  final sideways = rotation == 90 || rotation == 270;
  final uprightWidth = sideways ? height : width;
  final uprightHeight = sideways ? width : height;
  final scale = math.min(
    maskedWidth / uprightWidth,
    maskedHeight / uprightHeight,
  );
  final fitWidth = (uprightWidth * scale).floor() ~/ 2 * 2;
  final fitHeight = (uprightHeight * scale).floor() ~/ 2 * 2;
  final left = (maskedWidth - fitWidth) ~/ 4 * 2;
  final top = (maskedHeight - fitHeight) ~/ 4 * 2;
  final result = _opaqueFrame();
  final columns = List<int>.generate(fitWidth, (x) => (x / scale).floor());
  for (var y = 0; y < fitHeight; y++) {
    final uy = (y / scale).floor();
    for (var x = 0; x < fitWidth; x++) {
      final ux = columns[x];
      final (rawX, rawY) = switch (rotation) {
        90 => (uy, height - 1 - ux),
        180 => (width - 1 - ux, height - 1 - uy),
        270 => (width - 1 - uy, ux),
        _ => (ux, uy),
      };
      result[(top + y) * maskedWidth + left + x] = _sample(luma, rawX, rawY);
      if (x.isEven && y.isEven) {
        final chromaIndex =
            ((top + y) ~/ 2) * (maskedWidth ~/ 2) + (left + x) ~/ 2;
        result[_lumaLength + chromaIndex] = _sample(u, rawX ~/ 2, rawY ~/ 2);
        result[_lumaLength + _chromaLength + chromaIndex] = _sample(
          v,
          rawX ~/ 2,
          rawY ~/ 2,
        );
      }
    }
  }
  return result;
}

int _sample(Plane plane, int x, int y) =>
    plane.bytes[y * plane.bytesPerRow + x * (plane.bytesPerPixel ?? 1)];

Future<_CategoryMask?> _segment(Uint8List frame) async {
  try {
    final result = await _segmentation.invokeMapMethod<String, Object>(
      'segment',
      {'frame': frame, 'width': maskedWidth, 'height': maskedHeight},
    );
    if (result == null) return null;
    final width = result['width'] as int;
    final height = result['height'] as int;
    final pixels = result['pixels'] as Uint8List;
    if (width <= 0 || height <= 0 || pixels.length != width * height)
      return null;
    return _CategoryMask(width, height, pixels);
  } catch (_) {
    return null;
  }
}

class _CategoryMask {
  const _CategoryMask(this.width, this.height, this.pixels);

  // MediaPipe's multiclass selfie model labels body skin separately from face skin.
  static const _hair = 1;
  static const _faceSkin = 3;
  static const _accessory = 5;
  final int width;
  final int height;
  final Uint8List pixels;

  Rect? faceBounds() {
    var left = width, top = height, right = 0, bottom = 0, count = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (pixels[y * width + x] != _faceSkin) continue;
        count++;
        left = math.min(left, x);
        top = math.min(top, y);
        right = math.max(right, x + 1);
        bottom = math.max(bottom, y + 1);
      }
    }
    if (count < width * height * 0.012) return null;
    return Rect.fromLTRB(
      left * maskedWidth / width,
      top * maskedHeight / height,
      right * maskedWidth / width,
      bottom * maskedHeight / height,
    );
  }

  Uint8List? visiblePixels(Rect face) {
    if (!face.isFinite || face.width < 36 || face.height < 36) return null;
    final allowed = Uint8List(width * height);
    var hasFace = false;
    for (var y = 0; y < height; y++) {
      final relativeY =
          ((y + 0.5) * maskedHeight / height - face.top) / face.height;
      if (relativeY < -1.0 || relativeY > 1.18) continue;
      for (var x = 0; x < width; x++) {
        final relativeX =
            ((x + 0.5) * maskedWidth / width - face.left) / face.width;
        if (relativeX < -0.55 || relativeX > 1.55) continue;
        final index = y * width + x;
        final category = pixels[index];
        final show = switch (category) {
          _faceSkin =>
            relativeX >= -0.28 && relativeX <= 1.28 && relativeY >= -0.35,
          _hair => true,
          _accessory =>
            relativeY <= 0.86 &&
                (relativeX <= 0.13 || relativeX >= 0.87 || relativeY <= -0.20),
          _ => false,
        };
        if (!show) continue;
        allowed[index] = 1;
        if (category == _faceSkin) hasFace = true;
      }
    }
    if (!hasFace) return null;
    final maskWeights = Uint8List(allowed.length);
    for (var y = 0; y < height; y++) {
      final middle = y * width;
      final above = y == 0 ? middle : middle - width;
      final below = y == height - 1 ? middle : middle + width;
      for (var x = 0; x < width; x++) {
        if (allowed[middle + x] == 0) continue;
        final left = math.max(0, x - 1);
        final right = math.min(width - 1, x + 1);
        final count =
            allowed[above + left] +
            allowed[above + x] +
            allowed[above + right] +
            allowed[middle + left] +
            allowed[middle + x] +
            allowed[middle + right] +
            allowed[below + left] +
            allowed[below + x] +
            allowed[below + right];
        maskWeights[middle + x] = math.min(count * 255 ~/ 5, 255);
      }
    }
    if (width == maskedWidth && height == maskedHeight) return maskWeights;
    final weights = Uint8List(_lumaLength);
    final columns = List<int>.generate(
      maskedWidth,
      (x) => x * width ~/ maskedWidth,
    );
    for (var y = 0; y < maskedHeight; y++) {
      final maskRow = (y * height ~/ maskedHeight) * width;
      final frameRow = y * maskedWidth;
      for (var x = 0; x < maskedWidth; x++) {
        weights[frameRow + x] = maskWeights[maskRow + columns[x]];
      }
    }
    return weights;
  }
}

Uint8List _blurBackground(Uint8List frame, Uint8List? sharpPixels) {
  final result = Uint8List(frame.length);
  _blurPlane(frame, result, 0, 1, sharpPixels);
  _blurPlane(frame, result, _lumaLength, 2, sharpPixels);
  _blurPlane(frame, result, _lumaLength + _chromaLength, 2, sharpPixels);
  return result;
}

Future<(Isolate, SendPort)> _startCompositor() async {
  final ready = ReceivePort();
  final isolate = await Isolate.spawn(_runCompositor, ready.sendPort);
  try {
    final worker = await ready.first.timeout(const Duration(seconds: 2));
    return (isolate, worker as SendPort);
  } catch (_) {
    isolate.kill(priority: Isolate.immediate);
    rethrow;
  } finally {
    ready.close();
  }
}

void _runCompositor(SendPort ready) {
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  inbox.listen((message) {
    final (frame, mask, reply) =
        message as (TransferableTypedData, TransferableTypedData?, SendPort);
    try {
      final output = _blurBackground(
        frame.materialize().asUint8List(),
        mask?.materialize().asUint8List(),
      );
      reply.send(TransferableTypedData.fromList([output]));
    } catch (_) {
      reply.send(null);
    }
  });
}

void _blurPlane(
  Uint8List frame,
  Uint8List result,
  int offset,
  int scale,
  Uint8List? sharpPixels,
) {
  final width = maskedWidth ~/ scale;
  final height = maskedHeight ~/ scale;
  final stride = width + 1;
  final radius =
      (sharpPixels == null ? _fallbackBlurRadius : _backgroundBlurRadius) ~/
      scale;
  final sums = Int32List(stride * (height + 1));
  for (var y = 0; y < height; y++) {
    var rowSum = 0;
    for (var x = 0; x < width; x++) {
      rowSum += frame[offset + y * width + x];
      sums[(y + 1) * stride + x + 1] = sums[y * stride + x + 1] + rowSum;
    }
  }
  for (var y = 0; y < height; y++) {
    final top = math.max(y - radius, 0);
    final bottom = math.min(y + radius + 1, height);
    for (var x = 0; x < width; x++) {
      final index = offset + y * width + x;
      final pixel = y * scale * maskedWidth + x * scale;
      var weight = sharpPixels?[pixel] ?? 0;
      if (scale == 2 && weight > 0) {
        weight = math.min(weight, sharpPixels![pixel + 1]);
        weight = math.min(weight, sharpPixels[pixel + maskedWidth]);
        weight = math.min(weight, sharpPixels[pixel + maskedWidth + 1]);
      }
      if (weight == 255) {
        result[index] = frame[index];
        continue;
      }
      final left = math.max(x - radius, 0);
      final right = math.min(x + radius + 1, width);
      final sum =
          sums[bottom * stride + right] -
          sums[bottom * stride + left] -
          sums[top * stride + right] +
          sums[top * stride + left];
      final blurred = sum / ((bottom - top) * (right - left));
      result[index] = (blurred + (frame[index] - blurred) * weight / 255)
          .round();
    }
  }
}
