import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latch/features/agent_console/data/pty_utf8_decoder.dart';

void main() {
  test(
    'decodes multibyte characters split across byte chunks incrementally',
    () {
      final bytes = utf8.encode('中文指令🚀abc');
      final output = StringBuffer();
      final decoder = PtyUtf8Decoder(output.write);
      for (var index = 0; index < bytes.length; index++) {
        decoder.add(<int>[bytes[index]]);
        if (index == 0) {
          expect(output.toString(), isEmpty);
        }
        if (index == 2) {
          expect(output.toString(), '中');
        }
      }

      expect(output.toString(), '中文指令🚀abc');
      expect(output.toString(), isNot(contains('\uFFFD')));
      decoder.close();
      expect(output.toString(), '中文指令🚀abc');
    },
  );

  test('emits ascii and complete characters before close', () {
    final output = StringBuffer();
    final decoder = PtyUtf8Decoder(output.write);
    decoder.add(utf8.encode('hello 中文'));
    expect(output.toString(), 'hello 中文');
    decoder.add(const <int>[0xF0, 0x9F]);
    expect(output.toString(), 'hello 中文');
    decoder.add(const <int>[0x9A, 0x80]);
    expect(output.toString(), 'hello 中文🚀');
    decoder.close();
    expect(output.toString(), 'hello 中文🚀');
  });

  test('close flushes incomplete trailing bytes as replacement character', () {
    final output = StringBuffer();
    final decoder = PtyUtf8Decoder(output.write);
    decoder.add(const <int>[0xE4, 0xB8]);
    expect(output.toString(), isEmpty);
    decoder.close();
    expect(output.toString(), '\uFFFD');
  });
}
