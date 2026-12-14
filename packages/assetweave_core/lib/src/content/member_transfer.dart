import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../errors.dart';

const incompleteCapture = AssetWeaveError(
  AssetWeaveErrorCode.incompleteCapture,
  'The artwork could not be preserved. Incomplete files were kept.',
);

final class SourceReadFailure implements Exception {
  const SourceReadFailure(this.reason);
  final CaptureFailureReason reason;
}

typedef ReadDeadline = Future<bool> Function(Future<bool> read);

Future<bool> waitForCaptureRead(Future<bool> read) =>
    read.timeout(const Duration(seconds: 120));

Future<({int byteCount, String sha256})> hashMember(
  Stream<List<int>> source, {
  required int ordinal,
  required int maxBytes,
  ReadDeadline waitForRead = waitForCaptureRead,
  void Function(List<int>)? write,
  CaptureFailureReason overrun = CaptureFailureReason.tooLarge,
  CaptureFailureReason empty = CaptureFailureReason.unreadable,
  void Function(int count)? onBytes,
}) async {
  final chunks = StreamIterator(source);
  final digest = DigestSink();
  final hash = sha256.startChunkedConversion(digest);
  var count = 0;
  var abandoned = false;
  try {
    while (true) {
      try {
        if (!await waitForRead(chunks.moveNext())) break;
      } on SourceReadFailure catch (error) {
        throw AssetWeaveError.incompleteSource(ordinal, error.reason);
      } on FileSystemException {
        throw AssetWeaveError.incompleteSource(
          ordinal,
          CaptureFailureReason.unreadable,
        );
      }
      final chunk = chunks.current;
      count += chunk.length;
      if (count > maxBytes) {
        throw AssetWeaveError.incompleteSource(ordinal, overrun);
      }
      hash.addSlice(chunk, 0, chunk.length, false);
      write?.call(chunk);
      onBytes?.call(count);
    }
    if (count == 0) throw AssetWeaveError.incompleteSource(ordinal, empty);
    hash.close();
    return (byteCount: count, sha256: digest.value.toString());
  } on TimeoutException {
    abandoned = true;
    throw AssetWeaveError.incompleteSource(
      ordinal,
      CaptureFailureReason.stalled,
    );
  } on CaptureStopped {
    abandoned = true;
    rethrow;
  } finally {
    if (abandoned) {
      // Discard delivery without waiting for a blocked OS read to settle.
      chunks.cancel().ignore();
    } else {
      await chunks.cancel();
    }
  }
}

final class DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
