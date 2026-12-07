import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:assetweave_core/src/windows_library_probe.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

/// A disconnected sync root with known data and no provider to recall it.
final class CloudSources {
  CloudSources._(this.directory);

  static final bytes = Uint8List.fromList([
    for (var i = 0; i < _size; i++) i % 251,
  ]);
  static const _size = 8192;

  final Directory directory;
  String get hydrated => p.join(directory.path, 'hydrated.bin');
  String get partial => p.join(directory.path, 'partial.bin');
  String get dehydrated => p.join(directory.path, 'dehydrated.bin');

  static CloudSources open(
    Directory parent, {
    void Function(Directory)? seedDirectoryTest,
  }) {
    final directory = Directory(p.join(parent.path, 'cloud'))..createSync();
    seedDirectoryTest?.call(directory);
    final fixture = CloudSources._(directory);
    using((arena) {
      final registration = arena<_Registration>();
      registration.ref
        ..size = sizeOf<_Registration>()
        ..name = 'AssetWeave test'.toNativeUtf16(allocator: arena)
        ..version = '1'.toNativeUtf16(allocator: arena);
      final policies = arena<_Policies>();
      policies.ref
        ..size = sizeOf<_Policies>()
        ..hydrationModifiers =
            4 // Allow auto dehydration of test files.
        ..population = seedDirectoryTest == null ? 3 : 2;
      _check(
        'CfRegisterSyncRoot',
        _register(
          directory.path.toNativeUtf16(allocator: arena),
          registration,
          policies,
          0,
        ),
      );
    });
    if (seedDirectoryTest != null) return fixture;
    try {
      fixture._make(fixture.hydrated);
      fixture._make(fixture.partial, offset: _size ~/ 2, length: _size ~/ 2);
      fixture._make(fixture.dehydrated, offset: 0, length: -1);
      return fixture;
    } catch (_) {
      fixture.close();
      rethrow;
    }
  }

  Directory placeholderDirectory(String name) => using((arena) {
    final folder = Directory(p.join(directory.path, name));
    final handle = _open(folder.path, arena, write: true, directory: true);
    try {
      final identity = arena<Uint8>()..value = 1;
      _check(
        'CfConvertToPlaceholder directory',
        _convert(handle, identity, 1, 5, nullptr, nullptr),
      );
      return folder;
    } finally {
      handle.close();
    }
  });

  void _make(String path, {int? offset, int? length}) => using((arena) {
    File(path).writeAsBytesSync(bytes, flush: true);
    final handle = _open(path, arena, write: true);
    try {
      final identity = arena<Uint8>()..value = 1;
      _check(
        'CfConvertToPlaceholder',
        _convert(handle, identity, 1, 1, nullptr, nullptr),
      );
      if (offset != null) {
        final range = arena<_Range>();
        range.ref
          ..offset = offset
          ..length = length!;
        _check(
          'CfUpdatePlaceholder',
          _update(handle, nullptr, nullptr, 0, range, 1, 0, nullptr, nullptr),
        );
      }
    } finally {
      handle.close();
    }
  });

  /// Bytes resident on disk, as reported by the Cloud Files filter.
  static int localBytes(String path) => using((arena) {
    final handle = _open(path, arena);
    try {
      final range = arena<_Range>();
      final used = arena<Uint32>();
      _check(
        'CfGetPlaceholderRangeInfo',
        _rangeInfo(handle, 1, 0, -1, range, sizeOf<_Range>(), used),
      );
      return used.value == 0 ? 0 : range.ref.length;
    } finally {
      handle.close();
    }
  });

  static Uint8List readLocal(String path) => using((arena) {
    final handle = _open(path, arena);
    try {
      final buffer = arena<Uint8>(_size);
      final read = arena<Uint32>();
      final result = ReadFile(handle, buffer, _size, read, null);
      if (!result.value) {
        throw StateError('Cloud test read failed: ${result.error}');
      }
      return Uint8List.fromList(buffer.asTypedList(read.value));
    } finally {
      handle.close();
    }
  });

  void close() => using((arena) {
    _check(
      'CfUnregisterSyncRoot',
      _unregister(directory.path.toNativeUtf16(allocator: arena)),
    );
  });
}

HANDLE _open(
  String path,
  Arena arena, {
  bool write = false,
  bool directory = false,
}) {
  final result = CreateFile(
    windowsNativePath(path, arena),
    write ? GENERIC_READ | GENERIC_WRITE : GENERIC_READ,
    write
        ? const FILE_SHARE_MODE(0)
        : FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
    null,
    OPEN_EXISTING,
    directory
        ? FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS
        : FILE_FLAG_OPEN_REPARSE_POINT,
    null,
  );
  if (!result.value.isValid) {
    throw StateError('Cloud test open failed: ${result.error}');
  }
  return result.value;
}

void _check(String name, int result) {
  if (result != 0) {
    throw StateError(
      '$name failed: 0x${result.toUnsigned(32).toRadixString(16)}',
    );
  }
}

final class _Registration extends Struct {
  @Uint32()
  external int size;
  external Pointer<Utf16> name;
  external Pointer<Utf16> version;
  external Pointer syncRootIdentity;
  @Uint32()
  external int syncRootIdentityLength;
  external Pointer fileIdentity;
  @Uint32()
  external int fileIdentityLength;
  @Array(16)
  external Array<Uint8> providerId;
}

final class _Policies extends Struct {
  @Uint32()
  external int size;
  @Uint16()
  external int hydration;
  @Uint16()
  external int hydrationModifiers;
  @Uint16()
  external int population;
  @Uint16()
  external int populationModifiers;
  @Uint32()
  external int inSync;
  @Uint32()
  external int hardLink;
  @Uint32()
  external int management;
}

final class _Range extends Struct {
  @Int64()
  external int offset;
  @Int64()
  external int length;
}

final _cloud = DynamicLibrary.open('CldApi.dll');
final _register = _cloud
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Pointer<_Registration>,
        Pointer<_Policies>,
        Uint32,
      ),
      int Function(
        Pointer<Utf16>,
        Pointer<_Registration>,
        Pointer<_Policies>,
        int,
      )
    >('CfRegisterSyncRoot');
final _unregister = _cloud
    .lookupFunction<
      Int32 Function(Pointer<Utf16>),
      int Function(Pointer<Utf16>)
    >('CfUnregisterSyncRoot');
final _convert = _cloud
    .lookupFunction<
      Int32 Function(Pointer, Pointer, Uint32, Uint32, Pointer, Pointer),
      int Function(HANDLE, Pointer, int, int, Pointer, Pointer)
    >('CfConvertToPlaceholder');
final _update = _cloud
    .lookupFunction<
      Int32 Function(
        Pointer,
        Pointer,
        Pointer,
        Uint32,
        Pointer<_Range>,
        Uint32,
        Uint32,
        Pointer,
        Pointer,
      ),
      int Function(
        HANDLE,
        Pointer,
        Pointer,
        int,
        Pointer<_Range>,
        int,
        int,
        Pointer,
        Pointer,
      )
    >('CfUpdatePlaceholder');
final _rangeInfo = _cloud
    .lookupFunction<
      Int32 Function(
        Pointer,
        Int32,
        Int64,
        Int64,
        Pointer<_Range>,
        Uint32,
        Pointer<Uint32>,
      ),
      int Function(HANDLE, int, int, int, Pointer<_Range>, int, Pointer<Uint32>)
    >('CfGetPlaceholderRangeInfo');
