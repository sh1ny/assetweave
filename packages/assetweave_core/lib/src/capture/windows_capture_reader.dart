import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

import '../content/member_transfer.dart';
import '../errors.dart';
import '../windows_library_probe.dart';

/// Reads metadata of the Windows path entry without opening or recalling it.
/// Run off the UI isolate: even an attribute query can block on a share.
({bool directory, int size})? captureSourceAttributes(String path) {
  var absolute = p.windows.normalize(path);
  if (!p.windows.isAbsolute(absolute) || absolute.startsWith(r'\\.\')) {
    return null;
  }
  if (absolute.startsWith(r'\\?\')) {
    absolute = absolute.substring(4);
  } else if (absolute.startsWith(r'\\')) {
    absolute = 'UNC\\${absolute.substring(2)}';
  }
  return using((arena) {
    final data = arena<WIN32_FILE_ATTRIBUTE_DATA>();
    final found = GetFileAttributesEx(
      windowsNativePath(absolute, arena),
      GetFileExInfoStandard,
      data,
    );
    if (!found.value) return null;
    final info = data.ref;
    return (
      directory: info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY != 0,
      size: (info.nFileSizeHigh << 32) | info.nFileSizeLow,
    );
  });
}

typedef SourceFacts = ({
  int volume,
  int fileIdLow,
  int fileIdHigh,
  int size,
  int lastWrite,
  int tag,
});

abstract interface class CaptureSourceReader {
  Stream<List<int>> read(
    String path, {
    SourceFacts? expected,
    void Function(SourceFacts)? onOpen,
  });
  void close();
  Future<void> get closed;
  void detach();
}

/// A console keeps timed-out readers counted until their handles really close.
final class CaptureReaderPool {
  CaptureReaderPool({
    required this._limit,
    this._open = WindowsCaptureReader.new,
    this.waitForRead = waitForCaptureRead,
  });

  final int _limit;
  final CaptureSourceReader Function() _open;
  final ReadDeadline waitForRead;
  final _active = <CaptureSourceReader>{};

  CaptureSourceReader acquire() {
    if (_active.length >= _limit) {
      throw const AssetWeaveError(
        AssetWeaveErrorCode.serviceUnavailable,
        'Other captures are still reading files. Try again.',
        retryable: true,
      );
    }
    final reader = _open();
    _active.add(reader);
    unawaited(
      reader.closed.then((_) {
        _active.remove(reader);
      }),
    );
    return reader;
  }

  /// Drop supervision only after the console has closed its library and is
  /// about to exit. In-flight native reads remain fenced from tool requests.
  void detachClosing() {
    for (final reader in _active) {
      reader.detach();
    }
  }
}

const _unreadable = SourceReadFailure(CaptureFailureReason.unreadable);
const _changed = SourceReadFailure(CaptureFailureReason.changed);
const _pull = 0;
const _closeFile = 1;
const _chunkSize = 64 * 1024;

/// One pull at a time; the reading isolate owns the handle and its native
/// buffer. Closing a consumer never waits for a pending Windows call.
final class WindowsCaptureReader implements CaptureSourceReader {
  WindowsCaptureReader() {
    _events.handler = (Object? event) {
      switch (event) {
        case final SendPort commands:
          _connected.complete(commands);
        case null:
          _finish();
        case List<Object?>():
          // The paired exit notification closes ports and fails a pending pull.
          break;
      }
    };
    unawaited(
      Isolate.spawn(
        _serveReader,
        (_events.sendPort, Isolate.current.controlPort),
        onExit: _events.sendPort,
        onError: _events.sendPort,
        debugName: 'AssetWeave source read',
      ).then<void>((_) {}, onError: (Object _, StackTrace _) => _finish()),
    );
  }

  final _events = RawReceivePort();
  final _connected = Completer<SendPort>();
  final _closed = Completer<void>();
  SendPort? _pending;

  @override
  Future<void> get closed => _closed.future;

  void _finish() {
    _events.close();
    if (!_connected.isCompleted) _connected.completeError(_unreadable);
    _pending?.send(_unreadable);
    _closed.complete();
  }

  @override
  Stream<List<int>> read(
    String path, {
    SourceFacts? expected,
    void Function(SourceFacts)? onOpen,
  }) async* {
    final commands = await _connected.future;
    final events = ReceivePort();
    _pending = events.sendPort;
    try {
      commands.send((path, expected, events.sendPort));
      await for (final event in events) {
        switch (event) {
          case final SourceFacts facts:
            onOpen?.call(facts);
          case final TransferableTypedData data:
            yield data.materialize().asUint8List();
          case final SourceReadFailure failure:
            throw failure;
          case null:
            return;
        }
        commands.send(_pull);
      }
    } finally {
      commands.send(_closeFile);
      _pending = null;
      events.close();
    }
  }

  @override
  void close() {
    unawaited(
      _connected.future.then<void>(
        (commands) => commands.send(null),
        onError: (Object _, StackTrace _) {},
      ),
    );
  }

  @override
  void detach() => _events.close();
}

Future<void> _serveReader((SendPort, SendPort) ports) async {
  final (ready, ownerControl) = ports;
  final requests = ReceivePort();
  final owner = Isolate(ownerControl)..addOnExitListener(requests.sendPort);
  ready.send(requests.sendPort);
  _SourceFile? file;
  SendPort? reply;
  try {
    await for (final request in requests) {
      try {
        switch (request) {
          case (
            final String path,
            final SourceFacts? expected,
            final SendPort target,
          ):
            reply = target;
            file = _SourceFile.open(path, expected);
            reply.send(file.start);
          case _pull:
            final data = file!.read();
            if (data == null) {
              file.close();
              file = null;
            }
            reply!.send(data);
          case _closeFile:
            file?.close();
            file = null;
          case null:
            return;
        }
      } on SourceReadFailure catch (failure) {
        file?.close();
        file = null;
        reply!.send(failure);
      }
    }
  } finally {
    owner.removeOnExitListener(requests.sendPort);
    file?.close();
    requests.close();
  }
}

final class _SourceFile {
  _SourceFile._(this._handle, this._arena, SourceFacts? expected) {
    start = _facts();
    if (expected != null && start != expected) throw _changed;
    _capacity = math.min(start.size, _chunkSize - 1) + 1;
    _buffer = _arena<Uint8>(_capacity);
    _count = _arena<Uint32>();
  }

  static _SourceFile open(String path, SourceFacts? expected) {
    final arena = Arena();
    HANDLE? handle;
    try {
      final absolute = p.windows.normalize(File(path).absolute.path);
      final opened = CreateFile(
        windowsNativePath(absolute, arena),
        GENERIC_READ,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
        null,
        OPEN_EXISTING,
        FILE_FLAG_OPEN_REPARSE_POINT,
        null,
      );
      if (!opened.value.isValid) throw _unreadable;
      handle = opened.value;
      return _SourceFile._(handle, arena, expected);
    } on FileSystemException {
      handle?.close();
      arena.releaseAll();
      throw _unreadable;
    } catch (_) {
      handle?.close();
      arena.releaseAll();
      rethrow;
    }
  }

  final HANDLE _handle;
  final Arena _arena;
  late final SourceFacts start;
  late final int _capacity;
  late final Pointer<Uint8> _buffer;
  late final Pointer<Uint32> _count;
  late final _info = _arena<BY_HANDLE_FILE_INFORMATION>();
  late final _id = _arena<_FileId>();
  late final _tag = _arena<_FileTag>();

  SourceFacts _facts() {
    if (GetFileType(_handle).value != FILE_TYPE_DISK ||
        !GetFileInformationByHandle(_handle, _info).value ||
        _getInformation(_handle, FileIdInfo, _id.cast(), sizeOf<_FileId>()) ==
            0) {
      throw _unreadable;
    }
    final info = _info.ref;
    final flags = info.dwFileAttributes;
    if (flags & FILE_ATTRIBUTE_DIRECTORY != 0) throw _unreadable;
    var tag = 0;
    if (flags & FILE_ATTRIBUTE_REPARSE_POINT != 0) {
      if (_getInformation(
            _handle,
            FileAttributeTagInfo,
            _tag.cast(),
            sizeOf<_FileTag>(),
          ) ==
          0) {
        throw _unreadable;
      }
      tag = _tag.ref.tag;
      const recallOnOpen = 0x40000;
      if ((tag & ~0xf000) != 0x9000001a ||
          _tag.ref.attributes &
                  (FILE_ATTRIBUTE_OFFLINE |
                      FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS |
                      recallOnOpen) !=
              0) {
        throw _unreadable;
      }
    }
    return (
      volume: _id.ref.volume,
      fileIdLow: _id.ref.id[0],
      fileIdHigh: _id.ref.id[1],
      size: (info.nFileSizeHigh << 32) | info.nFileSizeLow,
      lastWrite:
          (info.ftLastWriteTime.dwHighDateTime << 32) |
          info.ftLastWriteTime.dwLowDateTime,
      tag: tag,
    );
  }

  TransferableTypedData? read() {
    if (!ReadFile(_handle, _buffer, _capacity, _count, null).value) {
      throw _unreadable;
    }
    final length = _count.value;
    if (length == 0) {
      if (_facts() != start) throw _changed;
      return null;
    }
    return TransferableTypedData.fromList([_buffer.asTypedList(length)]);
  }

  void close() {
    _handle.close();
    _arena.releaseAll();
  }
}

// The pinned Win32 package includes the information-class enum but not this
// function or its result layouts.
final class _FileId extends Struct {
  @Uint64()
  external int volume;
  @Array(2)
  external Array<Uint64> id;
}

final class _FileTag extends Struct {
  @Uint32()
  external int attributes;
  @Uint32()
  external int tag;
}

final _getInformation = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Int32 Function(Pointer, Int32, Pointer<Void>, Uint32),
      int Function(HANDLE, int, Pointer<Void>, int)
    >('GetFileInformationByHandleEx');
