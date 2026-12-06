import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../errors.dart';

const incompleteCapture = AssetWeaveError(
  AssetWeaveErrorCode.incompleteCapture,
  'The artwork could not be preserved. Incomplete files were kept.',
);

typedef ReadDeadline = Future<bool> Function(Future<bool> read);

Future<bool> waitForCaptureRead(Future<bool> read) =>
    read.timeout(const Duration(seconds: 120));

Future<({int byteCount, String sha256})> hashMember(
  Stream<List<int>> source, {
  required int maxBytes,
  ReadDeadline waitForRead = waitForCaptureRead,
  void Function(List<int>)? write,
}) async {
  final chunks = StreamIterator(source);
  final digest = DigestSink();
  final hash = sha256.startChunkedConversion(digest);
  var count = 0;
  var abandoned = false;
  try {
    while (await waitForRead(chunks.moveNext())) {
      final chunk = chunks.current;
      count += chunk.length;
      if (count > maxBytes) throw incompleteCapture;
      hash.addSlice(chunk, 0, chunk.length, false);
      write?.call(chunk);
    }
    if (count == 0) throw incompleteCapture;
    hash.close();
    return (byteCount: count, sha256: digest.value.toString());
  } on TimeoutException {
    abandoned = true;
    // dart:io closes a stream's handle when its in-flight read settles.
    // Cancel delivery now without waiting for a stalled OS read to return.
    chunks.cancel().ignore();
    throw incompleteCapture;
  } on FileSystemException {
    throw incompleteCapture;
  } finally {
    if (!abandoned) await chunks.cancel();
  }
}

final class DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
