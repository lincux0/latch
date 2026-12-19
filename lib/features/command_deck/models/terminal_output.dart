/// Lightweight terminal output renderer for command deck display.
///
/// Handles carriage returns, backspace, tabs and common ANSI CSI/OSC sequences
/// so progress bars and spinner output stay readable in the mobile UI.
class TerminalOutputBuffer {
  static const int maxRows = 10000;
  static const int maxCols = 4096;

  final List<List<int>> _rows = <List<int>>[<int>[]];
  int _row = 0;
  int _col = 0;
  _TerminalState _state = _TerminalState.normal;
  final StringBuffer _csi = StringBuffer();
  bool _oscEsc = false;
  int _savedRow = 0;
  int _savedCol = 0;

  String get text {
    final lines = <String>[
      for (final row in _rows)
        String.fromCharCodes(row).replaceFirst(RegExp(r' +$'), ''),
    ];
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    return lines.join('\n');
  }

  void feed(String chunk) {
    for (final rune in chunk.runes) {
      _feedRune(rune);
    }
  }

  void _feedRune(int rune) {
    switch (_state) {
      case _TerminalState.normal:
        if (rune == 0x1b) {
          _state = _TerminalState.escape;
          return;
        }
        if (rune == 0x0d) {
          _col = 0;
          return;
        }
        if (rune == 0x0a) {
          _nextLine();
          return;
        }
        if (rune == 0x08) {
          if (_col > 0) {
            _col--;
          }
          return;
        }
        if (rune == 0x09) {
          _col = (((_col ~/ 8) + 1) * 8).clamp(0, maxCols - 1);
          return;
        }
        if (rune < 0x20 || rune == 0x7f) {
          return;
        }
        _writeRune(rune);
      case _TerminalState.escape:
        _handleEscape(rune);
      case _TerminalState.csi:
        _handleCsi(rune);
      case _TerminalState.osc:
        _handleOsc(rune);
      case _TerminalState.charset:
        _state = _TerminalState.normal;
    }
  }

  void _handleEscape(int rune) {
    switch (rune) {
      case 0x5b: // [
        _csi.clear();
        _state = _TerminalState.csi;
      case 0x5d: // ]
      case 0x50: // P
      case 0x5e: // ^
      case 0x5f: // _
        _oscEsc = false;
        _state = _TerminalState.osc;
      case 0x28: // (
      case 0x29: // )
      case 0x2a: // *
      case 0x2b: // +
        _state = _TerminalState.charset;
      case 0x37: // 7
        _savedRow = _row;
        _savedCol = _col;
        _state = _TerminalState.normal;
      case 0x38: // 8
        _row = _savedRow.clamp(0, maxRows - 1);
        _col = _savedCol.clamp(0, maxCols - 1);
        _ensureRow(_row);
        _state = _TerminalState.normal;
      case 0x1b:
        // Stay in escape state for repeated ESC.
      default:
        _state = _TerminalState.normal;
    }
  }

  void _handleCsi(int rune) {
    if (rune == 0x1b) {
      _state = _TerminalState.escape;
      return;
    }
    if (rune >= 0x40 && rune <= 0x7e) {
      final params = _csi.toString();
      _csi.clear();
      _state = _TerminalState.normal;
      _applyCsi(params, String.fromCharCode(rune));
      return;
    }
    if (rune == 0x07) {
      _csi.clear();
      _state = _TerminalState.normal;
      return;
    }
    if (_csi.length < 64) {
      _csi.writeCharCode(rune);
    }
  }

  void _handleOsc(int rune) {
    if (_oscEsc) {
      _oscEsc = false;
      if (rune == 0x5c) {
        _state = _TerminalState.normal;
        return;
      }
    }
    if (rune == 0x1b) {
      _oscEsc = true;
      return;
    }
    if (rune == 0x07) {
      _state = _TerminalState.normal;
    }
  }

  void _applyCsi(String rawParams, String finalByte) {
    var paramsText = rawParams;
    if (paramsText.isNotEmpty &&
        const <String>['?', '>', '<', '=', '!'].contains(paramsText[0])) {
      paramsText = paramsText.substring(1);
    }
    final parts = paramsText.isEmpty
        ? const <String>[]
        : paramsText.split(';');
    int rawParam(int index, int fallback) {
      if (index >= parts.length) {
        return fallback;
      }
      return int.tryParse(parts[index]) ?? fallback;
    }

    int countParam(int index, {int max = maxCols}) {
      final value = rawParam(index, 1);
      if (value <= 0) {
        return 1;
      }
      return value > max ? max : value;
    }

    switch (finalByte) {
      case 'A':
        _moveRow(-countParam(0, max: maxRows));
      case 'B':
        _moveRow(countParam(0, max: maxRows));
      case 'C':
        _col = (_col + countParam(0)).clamp(0, maxCols - 1);
      case 'D':
        _col = (_col - countParam(0)).clamp(0, maxCols - 1);
      case 'E':
        _moveRow(countParam(0, max: maxRows));
        _col = 0;
      case 'F':
        _moveRow(-countParam(0, max: maxRows));
        _col = 0;
      case 'G':
        _col = (countParam(0) - 1).clamp(0, maxCols - 1);
      case 'H':
      case 'f':
        _row = (countParam(0, max: maxRows) - 1).clamp(0, maxRows - 1);
        _col = (countParam(1) - 1).clamp(0, maxCols - 1);
        _ensureRow(_row);
      case 'd':
        _row = (countParam(0, max: maxRows) - 1).clamp(0, maxRows - 1);
        _ensureRow(_row);
      case 'J':
        _eraseDisplay(rawParam(0, 0));
      case 'K':
        _eraseLine(rawParam(0, 0));
      case 's':
        _savedRow = _row;
        _savedCol = _col;
      case 'u':
        _row = _savedRow.clamp(0, maxRows - 1);
        _col = _savedCol.clamp(0, maxCols - 1);
        _ensureRow(_row);
      default:
        // SGR colors, cursor visibility and other modes do not affect text.
        break;
    }
  }

  void _eraseDisplay(int mode) {
    switch (mode) {
      case 0:
        final row = _rows[_row];
        if (_col < row.length) {
          row.removeRange(_col, row.length);
        }
        if (_row + 1 < _rows.length) {
          _rows.removeRange(_row + 1, _rows.length);
        }
      case 1:
        final current = _rows[_row];
        final end = _col.clamp(0, current.length);
        for (var index = 0; index < end; index++) {
          current[index] = 0x20;
        }
        _rows
          ..clear()
          ..add(current);
        _row = 0;
      default:
        _rows
          ..clear()
          ..add(<int>[]);
        _row = 0;
        _col = 0;
    }
  }

  void _eraseLine(int mode) {
    final row = _rows[_row];
    switch (mode) {
      case 0:
        if (_col < row.length) {
          row.removeRange(_col, row.length);
        }
      case 1:
        final end = (_col + 1).clamp(0, row.length);
        for (var index = 0; index < end; index++) {
          row[index] = 0x20;
        }
      default:
        row.clear();
    }
  }

  void _moveRow(int delta) {
    final target = _row + delta;
    _row = target.clamp(0, maxRows - 1);
    _ensureRow(_row);
  }

  void _ensureRow(int row) {
    final bounded = row.clamp(0, maxRows - 1);
    while (_rows.length <= bounded) {
      _rows.add(<int>[]);
    }
  }

  void _nextLine() {
    if (_row < maxRows - 1) {
      _row++;
    }
    _col = 0;
    _ensureRow(_row);
  }

  void _writeRune(int rune) {
    _ensureRow(_row);
    final row = _rows[_row];
    final col = _col.clamp(0, maxCols - 1);
    if (col > row.length) {
      row.addAll(List<int>.filled(col - row.length, 0x20));
    }
    if (col == row.length) {
      row.add(rune);
    } else {
      row[col] = rune;
    }
    _col = (col + 1).clamp(0, maxCols - 1);
  }
}

enum _TerminalState { normal, escape, csi, osc, charset }
