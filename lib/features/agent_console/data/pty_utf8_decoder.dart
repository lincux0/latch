import 'dart:convert';

class PtyUtf8Decoder {
  PtyUtf8Decoder(this.onText) {
    _sink = const Utf8Decoder(allowMalformed: true).startChunkedConversion(
      ChunkedConversionSink<String>.withCallback((chunks) {
        for (final chunk in chunks) {
          onText(chunk);
        }
      }),
    );
  }

  final void Function(String text) onText;
  late final ByteConversionSink _sink;

  void add(List<int> bytes) {
    _sink.add(bytes);
  }

  void close() {
    _sink.close();
  }
}
