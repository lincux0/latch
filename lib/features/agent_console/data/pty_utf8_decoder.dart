import 'dart:convert';

class PtyUtf8Decoder {
  PtyUtf8Decoder(this.onText);

  final void Function(String text) onText;
  List<int> _pending = <int>[];

  void add(List<int> bytes) {
    if (bytes.isEmpty) {
      return;
    }
    final data = _pending.isEmpty
        ? List<int>.of(bytes)
        : <int>[..._pending, ...bytes];
    final tailStart = _incompleteTailStart(data);
    _pending = tailStart < data.length ? data.sublist(tailStart) : <int>[];
    if (tailStart == 0) {
      return;
    }
    final text = utf8.decode(data.sublist(0, tailStart), allowMalformed: true);
    if (text.isNotEmpty) {
      onText(text);
    }
  }

  void close() {
    if (_pending.isEmpty) {
      return;
    }
    final text = utf8.decode(_pending, allowMalformed: true);
    _pending = <int>[];
    if (text.isNotEmpty) {
      onText(text);
    }
  }

  static int _incompleteTailStart(List<int> data) {
    var leadIndex = data.length - 1;
    while (leadIndex >= 0 && (data[leadIndex] & 0xC0) == 0x80) {
      leadIndex--;
    }
    if (leadIndex < 0) {
      return data.length;
    }
    final lead = data[leadIndex];
    final int expected;
    if (lead <= 0x7F) {
      return data.length;
    } else if (lead >= 0xC2 && lead <= 0xDF) {
      expected = 2;
    } else if (lead >= 0xE0 && lead <= 0xEF) {
      expected = 3;
    } else if (lead >= 0xF0 && lead <= 0xF4) {
      expected = 4;
    } else {
      return data.length;
    }
    final available = data.length - leadIndex;
    if (available >= expected) {
      return data.length;
    }
    for (var index = leadIndex + 1; index < data.length; index++) {
      if ((data[index] & 0xC0) != 0x80) {
        return data.length;
      }
    }
    return leadIndex;
  }
}
