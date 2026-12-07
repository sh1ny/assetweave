/// An observed directory name or registered artifact ID, with operation
/// identity only when it was supplied by the catalog or verified on disk.
typedef ContentRecoveryEntry = ({String name, String? operationId});

/// The findings from one read-only scan, not a catalog snapshot.
final class ContentRecovery {
  ContentRecovery({
    required List<ContentRecoveryEntry> incompleteStaging,
    required List<ContentRecoveryEntry> publishedOrphans,
    required List<ContentRecoveryEntry> unavailableRegistered,
  }) : incompleteStaging = List.unmodifiable(incompleteStaging),
       publishedOrphans = List.unmodifiable(publishedOrphans),
       unavailableRegistered = List.unmodifiable(unavailableRegistered);

  final List<ContentRecoveryEntry> incompleteStaging;
  final List<ContentRecoveryEntry> publishedOrphans;
  final List<ContentRecoveryEntry> unavailableRegistered;

  Map<String, Object?> toJson() => {
    'incompleteStaging': _entries(incompleteStaging),
    'publishedOrphans': _entries(publishedOrphans),
    'unavailableRegistered': _entries(unavailableRegistered),
  };

  static List<Map<String, Object?>> _entries(
    List<ContentRecoveryEntry> entries,
  ) => [
    for (final entry in entries)
      {'name': entry.name, 'operationId': ?entry.operationId},
  ];
}
