part of 'config_file.dart';

const _permission = ConfigFailure(
  'The existing file permissions could not be preserved.',
);
const _differentOwner = ConfigFailure(
  'The existing file has a different owner.',
);
const _hardLinked = ConfigFailure('The existing file has multiple hard links.');
const _stageFailure = ConfigFailure(
  'The file could not be staged. Check that the directory is writable.',
);
final _allShares = FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE;

// SECURITY_INFORMATION and SECURITY_DESCRIPTOR_CONTROL flags.
const _ownerInformation = 1;
const _daclInformation = 4;
const _protectDacl = 0x80000000;
const _unprotectDacl = 0x20000000;
const _daclPresent = 0x0004;
const _daclInherited = 0x0400;
const _daclProtected = 0x1000;

final _advapi = DynamicLibrary.open('advapi32.dll');
final _getSecurity = _advapi
    .lookupFunction<
      Int32 Function(Pointer, Uint32, Pointer, Uint32, Pointer<Uint32>),
      int Function(Pointer, int, Pointer, int, Pointer<Uint32>)
    >('GetKernelObjectSecurity');
final _setSecurity = _advapi
    .lookupFunction<
      Uint32 Function(
        Pointer,
        Int32,
        Uint32,
        Pointer,
        Pointer,
        Pointer,
        Pointer,
      ),
      int Function(Pointer, int, int, Pointer, Pointer, Pointer, Pointer)
    >('SetSecurityInfo');

_FileSecurity _securityDescriptor(String path) => using((arena) {
  final handle = CreateFile(
    windowsNativePath(path, arena),
    READ_CONTROL,
    _allShares,
    null,
    OPEN_EXISTING,
    FILE_FLAG_OPEN_REPARSE_POINT,
    null,
  ).value;
  if (handle == INVALID_HANDLE_VALUE) throw _permission;
  try {
    return _readSecurity(handle, arena);
  } finally {
    CloseHandle(handle);
  }
});

_FileSecurity _readSecurity(HANDLE handle, Arena arena) {
  final info = arena<BY_HANDLE_FILE_INFORMATION>();
  if (!GetFileInformationByHandle(handle, info).value ||
      GetFileType(handle).value != FILE_TYPE_DISK) {
    throw _permission;
  }
  if (info.ref.dwFileAttributes &
          (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT) !=
      0) {
    throw _unsafePath;
  }
  final length = arena<Uint32>();
  const requested = _ownerInformation | _daclInformation;
  _getSecurity(handle, requested, nullptr, 0, length);
  final capacity = length.value;
  if (capacity < 20) throw _permission;
  final native = arena<Uint8>(capacity);
  if (_getSecurity(handle, requested, native, capacity, length) == 0) {
    throw _permission;
  }
  return _FileSecurity(
    ByteData.sublistView(Uint8List.fromList(native.asTypedList(length.value))),
    info.ref.nNumberOfLinks,
  );
}

// GetKernelObjectSecurity returns a self-relative descriptor: each DWORD in
// its header locates an owner SID or ACL in the same buffer.
final class _FileSecurity {
  _FileSecurity(this._bytes, this.links) {
    if (_owner == 0) throw _permission;
  }

  final ByteData _bytes;
  final int links;

  int get _owner => _bytes.getUint32(4, Endian.little);
  int get _dacl => _bytes.getUint32(16, Endian.little);
  int get _control =>
      _bytes.getUint16(2, Endian.little) &
      (_daclPresent | _daclInherited | _daclProtected);

  bool hasOwner(_FileSecurity other) {
    final start = _owner;
    final length = 8 + 4 * _bytes.getUint8(start + 1);
    final otherStart = other._owner;
    return _bytes.getUint8(start + 1) ==
            other._bytes.getUint8(otherStart + 1) &&
        _equalBytes(other, start, otherStart, length);
  }

  bool hasDacl(_FileSecurity other) {
    if (_control != other._control) return false;
    final start = _dacl;
    final otherStart = other._dacl;
    if (start == 0 || otherStart == 0) return start == otherStart;
    final length = _bytes.getUint16(start + 2, Endian.little);
    return length == other._bytes.getUint16(otherStart + 2, Endian.little) &&
        _equalBytes(other, start, otherStart, length);
  }

  bool matches(_FileSecurity other) =>
      links == other.links && hasOwner(other) && hasDacl(other);

  bool _equalBytes(_FileSecurity other, int start, int otherStart, int length) {
    for (var i = 0; i < length; i++) {
      if (_bytes.getUint8(start + i) != other._bytes.getUint8(otherStart + i)) {
        return false;
      }
    }
    return true;
  }
}

HANDLE _createStage(String path, {required bool preserveSecurity}) => using((
  arena,
) {
  final handle = CreateFile(
    windowsNativePath(path, arena),
    GENERIC_WRITE | DELETE | (preserveSecurity ? READ_CONTROL | WRITE_DAC : 0),
    FILE_SHARE_READ,
    null,
    CREATE_NEW,
    FILE_ATTRIBUTE_NORMAL,
    null,
  ).value;
  if (handle == INVALID_HANDLE_VALUE) throw _stageFailure;
  return handle;
});

void _protectStage(HANDLE stage, _FileSecurity source) => using((arena) {
  final initial = _readSecurity(stage, arena);
  if (initial.links != 1) throw _hardLinked;
  if (!source.hasOwner(initial)) throw _differentOwner;
  if (source.hasDacl(initial)) return;
  final offset = source._dacl;
  final Pointer<Uint8> acl;
  if (offset == 0) {
    acl = nullptr;
  } else {
    final bytes = Uint8List.sublistView(source._bytes, offset);
    acl = arena<Uint8>(bytes.length);
    acl.asTypedList(bytes.length).setAll(0, bytes);
  }
  const fileObject = 1; // SE_FILE_OBJECT.
  final inheritance = source._control & _daclProtected != 0
      ? _protectDacl
      : _unprotectDacl;
  if (_setSecurity(
            stage,
            fileObject,
            _daclInformation | inheritance,
            nullptr,
            nullptr,
            acl,
            nullptr,
          ) !=
          0 ||
      !source.matches(_readSecurity(stage, arena))) {
    throw _permission;
  }
});

void _writeStage(HANDLE stage, Uint8List bytes) => using((arena) {
  final capacity = math.min(bytes.length, 64 * 1024);
  if (capacity > 0) {
    final native = arena<Uint8>(capacity);
    final buffer = native.asTypedList(capacity);
    final count = arena<Uint32>();
    for (var offset = 0; offset < bytes.length;) {
      final length = math.min(capacity, bytes.length - offset);
      buffer.setRange(0, length, bytes, offset);
      if (!WriteFile(stage, native, length, count, null).value ||
          count.value != length) {
        throw _stageFailure;
      }
      offset += length;
    }
  }
  if (!FlushFileBuffers(stage).value) throw _stageFailure;
});

void _discardStage(HANDLE handle) => using((arena) {
  // Use DELETE access acquired when the empty stage was created; its copied
  // DACL may no longer permit reopening it for cleanup.
  final disposition = arena<Uint8>()..value = 1;
  if (!SetFileInformationByHandle(
    handle,
    FileDispositionInfo,
    disposition,
    1,
  ).value) {
    throw const ConfigFailure('The staged file could not be removed.');
  }
});

/// Never repeat the rename: the folder can change after the last checks. The
/// look at the target after a lost reason only chooses the message.
void _publish(
  HANDLE stage,
  String target, {
  required bool replace,
  required SetFileInformationFunction setInformation,
}) => using((arena) {
  // FILE_RENAME_INFO holds an aligned HANDLE after its flags, then a DWORD
  // byte length and the variable-length UTF-16 filename. Rename by handle
  // so publication cannot pick up a different entry at the stage path.
  final path = r'\\?\' + target;
  final lengthOffset = 2 * sizeOf<IntPtr>();
  final nameOffset = lengthOffset + sizeOf<Uint32>();
  final size = nameOffset + (path.length + 1) * sizeOf<Uint16>();
  final info = arena<Uint8>(size);
  info.value = replace ? 1 : 0;
  (info + lengthOffset).cast<Uint32>().value = path.length * sizeOf<Uint16>();
  (info + nameOffset)
      .cast<Uint16>()
      .asTypedList(path.length)
      .setAll(0, path.codeUnits);
  final result = setInformation(stage, FileRenameInfo, info, size);
  if (result.value) return;
  if (!replace &&
      (result.error == ERROR_FILE_EXISTS ||
          result.error == ERROR_ALREADY_EXISTS ||
          (result.error == ERROR_SUCCESS &&
              windowsEntryAttributes(target) != null))) {
    throw _changed;
  }
  throw const ConfigFailure(
    'The file could not be published. Check that it is writable and not in use.',
  );
});
