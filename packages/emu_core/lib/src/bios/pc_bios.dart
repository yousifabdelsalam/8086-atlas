import '../cpu/instruction.dart';
import '../cpu/registers.dart';
import '../trace/step_trace.dart';
import 'services.dart';
import 'text_video.dart';

/// The MVP set of BIOS and DOS services, implemented natively.
///
/// Each service reads its inputs from registers through [ServiceHost], so the
/// trace shows which registers it used, and writes the screen through emulated
/// memory, so undo restores it.
final class PcBios implements InterruptServices {
  const PcBios();

  static const _vectors = {0x00, 0x03, 0x04, 0x10, 0x15, 0x16, 0x1A, 0x20, 0x21};

  /// Longest `$`-terminated string INT 21h/09h prints before giving up.
  static const maxPrintLength = 4000;

  @override
  bool handles(int vector) => _vectors.contains(vector);

  @override
  ServiceOutcome service(int vector, ServiceHost host) => switch (vector) {
        0x00 => _divideError(host),
        0x03 => _breakpoint(host),
        0x04 => _done(0x04, null, 'int04.overflow'),
        0x10 => _int10(host),
        0x15 => _int15(host),
        0x16 => _int16(host),
        0x1A => _int1a(host),
        0x20 => _terminate(host, 0x20, null, 0),
        0x21 => _int21(host),
        _ => _unsupported(host, vector, null),
      };

  ServiceDone _done(
    int vector,
    int? function,
    String name, [
    Map<String, Object> details = const {},
  ]) =>
      ServiceDone(ServiceCall(
        vector: vector,
        function: function,
        name: name,
        supported: true,
        details: details,
      ));

  ServiceOutcome _unsupported(ServiceHost host, int vector, int? function) {
    final fn = function == null ? '' : ' AH = ${hexText(function, pad: 2)}';
    host.notice(EmuNotice(
      NoticeLevel.warning,
      'bios.unsupported_service',
      'INT ${hexText(vector, pad: 2)}$fn is not emulated yet; '
          'it returned without doing anything.',
    ));
    return ServiceDone(ServiceCall(
      vector: vector,
      function: function,
      name: 'unsupported',
      supported: false,
    ));
  }

  ServiceOutcome _divideError(ServiceHost host) {
    host.fault(
      'cpu.divide_error',
      'Divide error (INT 0): division by zero or the result does not fit.',
    );
    return _done(0x00, null, 'int00.divide_error');
  }

  /// INT 3: the breakpoint. emu8086 stops the program here, and the
  /// many teaching programs use `INT 3h` as their last instruction, so the
  /// machine stops too (Step continues nothing; Reset starts again).
  ServiceOutcome _breakpoint(ServiceHost host) {
    host.stop();
    return _done(0x03, null, 'int03.breakpoint');
  }

  ServiceOutcome _terminate(
    ServiceHost host,
    int vector,
    int? function,
    int code,
  ) {
    host.terminate(code);
    return _done(
      vector,
      function,
      vector == 0x20 ? 'int20.terminate' : 'int21.terminate',
      {'exitCode': code},
    );
  }

  // ------------------------------------------------------------ INT 10h

  ServiceOutcome _int10(ServiceHost host) {
    final ah = host.reg8(Reg8.ah);
    final video = TextVideo(host);
    switch (ah) {
      case 0x00:
        final mode = host.reg8(Reg8.al);
        host.write8(BiosLayout.bdaSegment, BiosLayout.bdaVideoMode, mode);
        video
          ..clear()
          ..setCursor(0, 0);
        return _done(0x10, ah, 'int10.set_mode', {'mode': mode});
      case 0x01:
        host.write8(BiosLayout.bdaSegment, BiosLayout.bdaCursorShape,
            host.reg8(Reg8.cl));
        host.write8(BiosLayout.bdaSegment, BiosLayout.bdaCursorShape + 1,
            host.reg8(Reg8.ch));
        return _done(0x10, ah, 'int10.cursor_shape');
      case 0x02:
        final row = host.reg8(Reg8.dh);
        final col = host.reg8(Reg8.dl);
        video.setCursor(row, col);
        return _done(0x10, ah, 'int10.set_cursor', {'row': row, 'column': col});
      case 0x03:
        final (row, col) = video.cursor;
        host
          ..setReg8(Reg8.dh, row)
          ..setReg8(Reg8.dl, col)
          ..setReg8(Reg8.cl,
              host.read8(BiosLayout.bdaSegment, BiosLayout.bdaCursorShape))
          ..setReg8(Reg8.ch,
              host.read8(BiosLayout.bdaSegment, BiosLayout.bdaCursorShape + 1));
        return _done(0x10, ah, 'int10.get_cursor', {'row': row, 'column': col});
      case 0x05:
        return _done(0x10, ah, 'int10.select_page');
      case 0x06 || 0x07:
        final lines = host.reg8(Reg8.al);
        video.scroll(
          up: ah == 0x06,
          lines: lines,
          top: host.reg8(Reg8.ch),
          left: host.reg8(Reg8.cl),
          bottom: host.reg8(Reg8.dh),
          right: host.reg8(Reg8.dl),
          attr: host.reg8(Reg8.bh),
        );
        return _done(0x10, ah, ah == 0x06 ? 'int10.scroll_up' : 'int10.scroll_down',
            {'lines': lines});
      case 0x08:
        final (row, col) = video.cursor;
        host
          ..setReg8(Reg8.al, video.charAt(row, col))
          ..setReg8(Reg8.ah, video.attrAt(row, col));
        return _done(0x10, ah, 'int10.read_char');
      case 0x09 || 0x0A:
        final char = host.reg8(Reg8.al);
        final attr = ah == 0x09 ? host.reg8(Reg8.bl) : null;
        final count = host.reg16(Reg16.cx);
        var (row, col) = video.cursor;
        for (var i = 0; i < count && row < TextVideo.rows; i++) {
          video.put(row, col, char, attr);
          if (++col >= TextVideo.cols) {
            col = 0;
            row++;
          }
        }
        return _done(
          0x10,
          ah,
          ah == 0x09 ? 'int10.write_char_attr' : 'int10.write_char',
          {'char': char, 'count': count, 'attribute': ?attr},
        );
      case 0x0E:
        final char = host.reg8(Reg8.al);
        video.teletype(char);
        return _done(0x10, ah, 'int10.teletype', {'char': char});
      case 0x0F:
        host
          ..setReg8(Reg8.al,
              host.read8(BiosLayout.bdaSegment, BiosLayout.bdaVideoMode))
          ..setReg8(Reg8.ah, TextVideo.cols)
          ..setReg8(Reg8.bh, 0);
        return _done(0x10, ah, 'int10.get_mode');
      case 0x13:
        return _writeString(host, video);
      default:
        return _unsupported(host, 0x10, ah);
    }
  }

  ServiceOutcome _writeString(ServiceHost host, TextVideo video) {
    final mode = host.reg8(Reg8.al);
    final attr = host.reg8(Reg8.bl);
    final length = host.reg16(Reg16.cx);
    final es = host.seg(SegReg.es);
    final bp = host.reg16(Reg16.bp);
    final saved = video.cursor;
    video.setCursor(host.reg8(Reg8.dh), host.reg8(Reg8.dl));
    final withAttrs = (mode & 2) != 0;
    final text = StringBuffer();
    var offset = bp;
    for (var i = 0; i < length; i++) {
      final char = host.read8(es, offset++);
      final a = withAttrs ? host.read8(es, offset++) : attr;
      text.writeCharCode(char);
      video.teletype(char, attr: a);
    }
    if ((mode & 1) == 0) video.setCursor(saved.$1, saved.$2);
    return _done(0x10, 0x13, 'int10.write_string', {'text': text.toString()});
  }

  // ------------------------------------------------------------ INT 15h

  ServiceOutcome _int15(ServiceHost host) {
    final ah = host.reg8(Reg8.ah);
    if (ah == 0x86) {
      host.setReturnFlag(Flag.cf, on: false);
      final micros = (host.reg16(Reg16.cx) << 16) | host.reg16(Reg16.dx);
      return _done(0x15, ah, 'int15.wait', {'microseconds': micros});
    }
    host.setReturnFlag(Flag.cf, on: true);
    return _unsupported(host, 0x15, ah);
  }

  // ------------------------------------------------------------ INT 16h

  ServiceOutcome _int16(ServiceHost host) {
    final ah = host.reg8(Reg8.ah);
    final kb = host.keyboard;
    switch (ah) {
      case 0x00 || 0x10:
        if (!kb.hasKey) {
          return ServiceNeedsKey(const ServiceCall(
            vector: 0x16,
            function: 0x00,
            name: 'int16.read_key',
            supported: true,
          ));
        }
        final key = kb.take();
        host.setReg16(Reg16.ax, key.word);
        return _done(0x16, ah, 'int16.read_key', {'char': key.ascii});
      case 0x01 || 0x11:
        final key = kb.peek();
        host.setReturnFlag(Flag.zf, on: key == null);
        if (key != null) host.setReg16(Reg16.ax, key.word);
        return _done(0x16, ah, 'int16.check_key', {'available': key != null});
      default:
        return _unsupported(host, 0x16, ah);
    }
  }

  // ------------------------------------------------------------ INT 1Ah

  ServiceOutcome _int1a(ServiceHost host) {
    final ah = host.reg8(Reg8.ah);
    if (ah != 0x00) return _unsupported(host, 0x1A, ah);
    final ticks = host.clock.now().biosTicks;
    host
      ..setReg16(Reg16.cx, ticks >> 16)
      ..setReg16(Reg16.dx, ticks & 0xFFFF)
      ..setReg8(Reg8.al, 0);
    return _done(0x1A, ah, 'int1a.get_ticks', {'ticks': ticks});
  }

  // ------------------------------------------------------------ INT 21h

  ServiceOutcome _int21(ServiceHost host) {
    final ah = host.reg8(Reg8.ah);
    final video = TextVideo(host);
    final kb = host.keyboard;
    ServiceNeedsKey waitKey(String name) => ServiceNeedsKey(
          ServiceCall(vector: 0x21, function: ah, name: name, supported: true),
        );

    switch (ah) {
      case 0x01:
        if (!kb.hasKey) return waitKey('int21.read_char_echo');
        final key = kb.take();
        video.teletype(key.ascii);
        host.setReg8(Reg8.al, key.ascii);
        return _done(0x21, ah, 'int21.read_char_echo', {'char': key.ascii});
      case 0x02:
        final char = host.reg8(Reg8.dl);
        video.teletype(char);
        host.setReg8(Reg8.al, char);
        return _done(0x21, ah, 'int21.write_char', {'char': char});
      case 0x06:
        final dl = host.reg8(Reg8.dl);
        if (dl != 0xFF) {
          video.teletype(dl);
          host.setReg8(Reg8.al, dl);
          return _done(0x21, ah, 'int21.direct_output', {'char': dl});
        }
        final key = kb.hasKey ? kb.take() : null;
        host
          ..setReg8(Reg8.al, key?.ascii ?? 0)
          ..setReturnFlag(Flag.zf, on: key == null);
        return _done(0x21, ah, 'int21.direct_input',
            {'available': key != null, if (key != null) 'char': key.ascii});
      case 0x07 || 0x08:
        if (!kb.hasKey) return waitKey('int21.read_char');
        final key = kb.take();
        host.setReg8(Reg8.al, key.ascii);
        return _done(0x21, ah, 'int21.read_char', {'char': key.ascii});
      case 0x09:
        return _printString(host, video);
      case 0x0A:
        if (!kb.hasLine) return waitKey('int21.buffered_input');
        return _bufferedInput(host, video);
      case 0x2C:
        final t = host.clock.now();
        host
          ..setReg8(Reg8.ch, t.hour)
          ..setReg8(Reg8.cl, t.minute)
          ..setReg8(Reg8.dh, t.second)
          ..setReg8(Reg8.dl, t.hundredths);
        return _done(0x21, ah, 'int21.get_time', {
          'hour': t.hour,
          'minute': t.minute,
          'second': t.second,
        });
      case 0x30:
        host
          ..setReg16(Reg16.ax, 0x0005)
          ..setReg16(Reg16.bx, 0)
          ..setReg16(Reg16.cx, 0);
        return _done(0x21, ah, 'int21.dos_version', {'major': 5, 'minor': 0});
      case 0x4C:
        return _terminate(host, 0x21, ah, host.reg8(Reg8.al));
      default:
        return _unsupported(host, 0x21, ah);
    }
  }

  ServiceOutcome _printString(ServiceHost host, TextVideo video) {
    final ds = host.seg(SegReg.ds);
    var offset = host.reg16(Reg16.dx);
    final text = StringBuffer();
    for (var i = 0; i < maxPrintLength; i++) {
      final char = host.read8(ds, offset);
      offset = (offset + 1) & 0xFFFF;
      if (char == 0x24) {
        return _done(0x21, 0x09, 'int21.print_string', {'text': text.toString()});
      }
      text.writeCharCode(char);
      video.teletype(char);
    }
    host.notice(const EmuNotice(
      NoticeLevel.warning,
      'dos.missing_terminator',
      'INT 21h/09h printed $maxPrintLength characters without finding the '
          "'\$' terminator. Did you forget to end the string with '\$'?",
    ));
    return _done(0x21, 0x09, 'int21.print_string', {'text': text.toString()});
  }

  ServiceOutcome _bufferedInput(ServiceHost host, TextVideo video) {
    final ds = host.seg(SegReg.ds);
    final dx = host.reg16(Reg16.dx);
    final max = host.read8(ds, dx);
    final kb = host.keyboard;
    final chars = <int>[];
    while (true) {
      final key = kb.take();
      if (key.ascii == 0x0D) break;
      if (key.ascii == 0x08) {
        if (chars.isNotEmpty) {
          chars.removeLast();
          video
            ..teletype(0x08)
            ..teletype(0x20)
            ..teletype(0x08);
        }
        continue;
      }
      if (max == 0 || chars.length >= max - 1) continue;
      chars.add(key.ascii);
      video.teletype(key.ascii);
    }
    video.teletype(0x0D);
    for (var i = 0; i < chars.length; i++) {
      host.write8(ds, dx + 2 + i, chars[i]);
    }
    host
      ..write8(ds, dx + 1, chars.length)
      ..write8(ds, dx + 2 + chars.length, 0x0D);
    return _done(0x21, 0x0A, 'int21.buffered_input',
        {'text': String.fromCharCodes(chars), 'length': chars.length});
  }
}
