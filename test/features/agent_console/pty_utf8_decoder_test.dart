import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latch/features/agent_console/data/pty_utf8_decoder.dart';

void main() {
  test('decodes multibyte characters split across byte chunks', () {
    final bytes = utf8.encode('中文指令🚀abc');
    final output = StringBuffer();
    final decoder = PtyUtf8Decoder(output.write);
    for (var index = 0; index < bytes.length; index++) {
      decoder.add(<int>[bytes[index]]);
    }
    decoder.close();

    expect(output.toString(), '中文指令🚀abc');
    expect(output.toString(), isNot(contains('\uFFFD')));
  });
}
