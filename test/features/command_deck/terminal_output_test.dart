import 'package:flutter_test/flutter_test.dart';
import 'package:latch/features/command_deck/models/terminal_output.dart';

void main() {
  test('renders plain lines and strips SGR color sequences', () {
    final buffer = TerminalOutputBuffer()
      ..feed('\x1b[32mready\x1b[0m\nsecond line\r\nthird');
    expect(buffer.text, 'ready\nsecond line\nthird');
  });

  test('progress updates overwrite the same line with carriage return', () {
    final buffer = TerminalOutputBuffer()
      ..feed('Downloading 10%\rDownloading 50%\rDownloading 100%\ndone');
    expect(buffer.text, 'Downloading 100%\ndone');
  });

  test('hides cursor and cleans spinner erase sequences', () {
    final buffer = TerminalOutputBuffer()
      ..feed(
        'Upgrade\n'
        '|\n'
        '● Using method: curl\n'
        '● From 2.6.0 → 2.6.1\n'
        '\x1b[?25l\n'
        '◐ Upgrading\x1b[999D\x1b[J●  Upgrading 100%\n'
        '\x1b[?25h└ Done',
      );
    expect(buffer.text, contains('●  Upgrading 100%'));
    expect(buffer.text, contains('└ Done'));
    expect(buffer.text, isNot(contains('?25')));
    expect(buffer.text, isNot(contains('[999D')));
    expect(buffer.text, isNot(contains('[J')));
  });

  test('handles escape sequences split across chunks', () {
    final buffer = TerminalOutputBuffer()
      ..feed('hello \x1b[3')
      ..feed('1mred\x1b[0')
      ..feed('m!');
    expect(buffer.text, 'hello red!');
  });

  test('handles backspace, erase line and cursor movement', () {
    final buffer = TerminalOutputBuffer()
      ..feed('abc\b\bXY')
      ..feed('\nprogress 50%\r\x1b[2Kprogress done\n')
      ..feed('line1\nline2\x1b[2A\x1b[2K\rupdated\n');
    expect(buffer.text, 'aXY\nupdated\nline1\nline2');
  });

  test('ignores OSC title and hyperlink sequences', () {
    final buffer = TerminalOutputBuffer()
      ..feed('\x1b]0;window title\x07visible\x1b]8;;https://example.com\x1b\\');
    expect(buffer.text, 'visible');
  });

  test('tabs and unicode text remain readable', () {
    final buffer = TerminalOutputBuffer()..feed('a\tb\n中文输出 ✓');
    expect(buffer.text, 'a       b\n中文输出 ✓');
  });

  test('clamps huge CSI cursor coordinates to prevent OOM', () {
    final buffer = TerminalOutputBuffer()
      ..feed('\x1b[99999999;99999999Hx')
      ..feed('\x1b[99999999G\x1b[99999999Cy');
    final lines = buffer.text.split('\n');
    expect(lines.length, lessThanOrEqualTo(TerminalOutputBuffer.maxRows));
    expect(lines.last.length, lessThanOrEqualTo(TerminalOutputBuffer.maxCols));
    expect(lines.last.endsWith('y'), isTrue);
  });
}
