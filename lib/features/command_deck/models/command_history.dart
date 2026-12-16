class CommandHistory<T> {
  CommandHistory({
    this.maxEntries = 20,
    this.maxBytes = 2 * 1024 * 1024,
    required this.sizeOf,
  }) : assert(maxEntries > 0),
       assert(maxBytes > 0);

  final int maxEntries;
  final int maxBytes;
  final int Function(T entry) sizeOf;
  final List<T> _entries = <T>[];
  int _totalBytes = 0;
  int _evictedCount = 0;

  List<T> get entries => List<T>.unmodifiable(_entries);
  int get totalBytes => _totalBytes;
  int get evictedCount => _evictedCount;

  void add(T entry) {
    _entries.insert(0, entry);
    _totalBytes += sizeOf(entry);
    while (_entries.length > maxEntries ||
        (_totalBytes > maxBytes && _entries.length > 1)) {
      final removed = _entries.removeLast();
      _totalBytes -= sizeOf(removed);
      _evictedCount++;
    }
  }
}
