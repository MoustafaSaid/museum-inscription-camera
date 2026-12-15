import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'quality_decision_engine.dart';
import 'quality_metrics.dart';

/// Appends one CSV row per analyzed frame to the app's Documents directory.
///
/// This exists because the wireless debug session cannot attach: instead of
/// reading numbers off the screen, the phone writes them to
/// `Documents/quality_session.csv`, which is pulled with
/// `xcrun devicectl device copy from --domain-type appDataContainer`.
///
/// Rows are buffered and flushed in batches; a write never blocks the camera
/// callback and a failed write is logged once, not per frame.
class QualitySessionLog {
  QualitySessionLog._(this._file);

  static const String fileName = 'quality_session.csv';
  static const int _flushEvery = 25;

  static const String header =
      't_ms,width,height,mean,std,p05,p50,p95,clipLow,clipHigh,lapVar,tenengrad,'
      'glare,largestGlare,tiltDeg,tiltR,edgeSupport,score,primary,secondary,'
      'capture,streak,elapsedUs';

  final File _file;
  final List<String> _rows = [];

  bool _headerWritten = false;
  bool _flushing = false;
  bool _writeErrorLogged = false;

  /// Absolute path inside the app container; shown in the UI for support.
  String get path => _file.path;

  static Future<QualitySessionLog?> open() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$fileName');
      if (await file.exists()) {
        await file.delete();
      }
      await file.create(recursive: true);
      return QualitySessionLog._(file);
    } catch (error) {
      debugPrint('[quality-log] could not open session file: $error');
      return null;
    }
  }

  /// Never awaited by the frame path: appends to an in-memory batch.
  void record(
    QualityMetrics m,
    FrameQualityResult result, {
    required Duration elapsed,
    required int streak,
  }) {
    final row = StringBuffer()
      ..write(DateTime.now().millisecondsSinceEpoch)
      ..write(',')
      ..write(m.width)
      ..write(',')
      ..write(m.height)
      ..write(',')
      ..write(m.meanLuma.toStringAsFixed(1))
      ..write(',')
      ..write(m.stdDev.toStringAsFixed(1))
      ..write(',')
      ..write(m.p05)
      ..write(',')
      ..write(m.p50)
      ..write(',')
      ..write(m.p95)
      ..write(',')
      ..write(m.clipLowRatio.toStringAsFixed(4))
      ..write(',')
      ..write(m.clipHighRatio.toStringAsFixed(4))
      ..write(',')
      ..write(m.lapVar.toStringAsFixed(1))
      ..write(',')
      ..write(m.tenengrad.toStringAsFixed(0))
      ..write(',')
      ..write(m.glareRatio.toStringAsFixed(4))
      ..write(',')
      ..write(m.largestGlare.toStringAsFixed(4))
      ..write(',')
      ..write(m.tiltDeviation.toStringAsFixed(2))
      ..write(',')
      ..write(m.tiltConfidence.toStringAsFixed(3))
      ..write(',')
      ..write(m.edgeSupport.toStringAsFixed(3))
      ..write(',')
      ..write(result.score.toStringAsFixed(0))
      ..write(',')
      ..write(result.primaryIssue.name)
      ..write(',')
      ..write(result.secondaryIssue?.name ?? '')
      ..write(',')
      ..write(result.canCaptureNow ? 1 : 0)
      ..write(',')
      ..write(streak)
      ..write(',')
      ..write(elapsed.inMicroseconds);

    _rows.add(row.toString());
    if (_rows.length >= _flushEvery) {
      unawaited(flush());
    }
  }

  Future<void> flush() async {
    if (_flushing || _rows.isEmpty) return;
    _flushing = true;
    final batch = List<String>.of(_rows);
    _rows.clear();
    try {
      final buffer = StringBuffer();
      if (!_headerWritten) {
        buffer.writeln(header);
        _headerWritten = true;
      }
      for (final row in batch) {
        buffer.writeln(row);
      }
      await _file.writeAsString(buffer.toString(), mode: FileMode.append);
    } catch (error) {
      if (!_writeErrorLogged) {
        _writeErrorLogged = true;
        debugPrint('[quality-log] write failed: $error');
      }
      // Keep the rows so a later flush can retry, unless they would grow forever.
      if (_rows.length < 500) _rows.insertAll(0, batch);
    } finally {
      _flushing = false;
    }
  }

  Future<void> close() async {
    await flush();
  }
}
