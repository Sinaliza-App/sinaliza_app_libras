String? firstNonEmptyMediaUrl(Iterable<dynamic> candidates) {
  for (final dynamic candidate in candidates) {
    if (candidate is! String) continue;
    final String trimmed = candidate.trim();
    if (trimmed.isNotEmpty && trimmed.toLowerCase() != 'null') {
      return trimmed;
    }
  }
  return null;
}
