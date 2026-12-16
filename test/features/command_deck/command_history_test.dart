import 'package:flutter_test/flutter_test.dart';
import 'package:latch/features/command_deck/models/command_history.dart';

void main() {
  test('keeps newest entries within count and byte budgets', () {
    final countLimited = CommandHistory<int>(
      maxEntries: 2,
      maxBytes: 1024,
      sizeOf: (value) => value,
    );
    countLimited.add(10);
    countLimited.add(20);
    countLimited.add(30);
    expect(countLimited.entries, <int>[30, 20]);
    expect(countLimited.evictedCount, 1);

    final byteLimited = CommandHistory<String>(
      maxEntries: 10,
      maxBytes: 70,
      sizeOf: (value) => int.parse(value),
    );
    byteLimited.add('40');
    byteLimited.add('30');
    byteLimited.add('20');
    expect(byteLimited.entries, <String>['20', '30']);
    expect(byteLimited.totalBytes, 50);
    expect(byteLimited.evictedCount, 1);

    final singleOversize = CommandHistory<int>(
      maxEntries: 10,
      maxBytes: 10,
      sizeOf: (value) => value,
    );
    singleOversize.add(99);
    expect(singleOversize.entries, <int>[99]);
    expect(singleOversize.evictedCount, 0);
  });
}
