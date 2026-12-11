import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

export '../core/text.dart' show plain;

// Superscript and subscript are real Unicode characters (x², CO₂), so they
// look right everywhere: lists, notifications, file names and copies pasted
// into Word. Bold, italic and underline are kept as **bold**, *italic* and
// __underline__ marks and drawn by [FText].

const _supFrom = '0123456789+-=()abcdefghijklmnoprstuvwxyzABDEGHIJKLMNOPRTUVW';
const _supTo = '⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻᴬᴮᴰᴱᴳᴴᴵᴶᴷᴸᴹᴺᴼᴾᴿᵀᵁⱽᵂ';
const _subFrom = '0123456789+-=()aehijklmnoprstuvx';
const _subTo = '₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ₐₑₕᵢⱼₖₗₘₙₒₚᵣₛₜᵤᵥₓ';

enum Script { sup, sub }

final _maps = {
  Script.sup: _pairs(_supFrom, _supTo),
  Script.sub: _pairs(_subFrom, _subTo),
};

Map<String, String> _pairs(String from, String to) {
  final f = from.runes.toList(), t = to.runes.toList();
  assert(f.length == t.length);
  return {for (var i = 0; i < f.length; i++) String.fromCharCode(f[i]): String.fromCharCode(t[i])};
}

/// "CO2" → "CO₂" with [Script.sub]. Characters with no small form stay as
/// they are.
String toScript(String s, Script kind) {
  final m = _maps[kind]!;
  return s.split('').map((c) => m[c] ?? c).join();
}

/// Back to normal characters.
String fromScript(String s) {
  final back = <String, String>{
    for (final m in _maps.values)
      for (final e in m.entries) e.value: e.key,
  };
  return s.runes.map((r) => back[String.fromCharCode(r)] ?? String.fromCharCode(r)).join();
}

bool _allIn(String s, Script kind) {
  final small = _maps[kind]!.values.toSet();
  final runes = s.runes.where((r) => String.fromCharCode(r).trim().isNotEmpty).toList();
  return runes.isNotEmpty && runes.every((r) => small.contains(String.fromCharCode(r)));
}


/// Draws **bold**, *italic* and __underline__ marks.
class FText extends StatelessWidget {
  const FText(this.text, {super.key, this.style, this.maxLines, this.overflow});
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) =>
      Text.rich(TextSpan(children: spans(text)), style: style, maxLines: maxLines, overflow: overflow ?? (maxLines == null ? null : TextOverflow.ellipsis));

  static final _mark = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|(?<![\w*])\*(?!\s)([^*\n]+?)(?<!\s)\*(?![\w*])', dotAll: true);

  static List<InlineSpan> spans(String text, [TextStyle base = const TextStyle()]) {
    final out = <InlineSpan>[];
    var at = 0;
    for (final m in _mark.allMatches(text)) {
      if (m.start > at) out.add(TextSpan(text: text.substring(at, m.start), style: base));
      final TextStyle st;
      final String inner;
      if (m[1] != null) {
        st = base.copyWith(fontWeight: FontWeight.w700);
        inner = m[1]!;
      } else if (m[2] != null) {
        st = base.copyWith(decoration: TextDecoration.underline);
        inner = m[2]!;
      } else {
        st = base.copyWith(fontStyle: FontStyle.italic);
        inner = m[3]!;
      }
      out.addAll(spans(inner, st));
      at = m.end;
    }
    if (at < text.length) out.add(TextSpan(text: text.substring(at), style: base));
    return out;
  }
}

/// Turns typed characters into superscript or subscript while a mode is on.
class _ScriptTyping extends TextInputFormatter {
  _ScriptTyping(this.mode);
  final Script? Function() mode;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final kind = mode();
    if (kind == null) return newValue;
    // Only plain typing: one or more new characters at the cursor.
    final added = newValue.text.length - oldValue.text.length;
    final end = newValue.selection.baseOffset;
    if (added <= 0 || !newValue.selection.isCollapsed || end < added) return newValue;
    final start = end - added;
    if (newValue.text.substring(0, start) != oldValue.text.substring(0, start)) return newValue;
    final typed = newValue.text.substring(start, end);
    final conv = toScript(typed, kind);
    if (conv == typed) return newValue;
    final text = newValue.text.replaceRange(start, end, conv);
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: start + conv.length));
  }
}

/// A text box with a small toolbar: x² and x₂ always, and B, I, U when
/// [rich] is on. Select text and press a button, or press x² or x₂ and type.
class FormatField extends StatefulWidget {
  const FormatField({
    super.key,
    required this.controller,
    this.rich = false,
    this.maxLines = 1,
    this.minLines,
    this.hintText,
    this.autofocus = false,
    this.onSubmitted,
    this.focusNode,
  });

  final TextEditingController controller;
  final bool rich;
  final int? maxLines;
  final int? minLines;
  final String? hintText;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;

  @override
  State<FormatField> createState() => _FormatFieldState();
}

class _FormatFieldState extends State<FormatField> {
  Script? _mode;
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  TextSelection get _sel {
    final s = widget.controller.selection;
    if (s.isValid) return s;
    final n = widget.controller.text.length;
    return TextSelection.collapsed(offset: n);
  }

  void _script(Script kind) {
    final c = widget.controller;
    final s = _sel;
    if (s.isCollapsed) {
      setState(() => _mode = _mode == kind ? null : kind);
    } else {
      final part = s.textInside(c.text);
      final conv = _allIn(part, kind) ? fromScript(part) : toScript(fromScript(part), kind);
      c.value = TextEditingValue(
        text: c.text.replaceRange(s.start, s.end, conv),
        selection: TextSelection(baseOffset: s.start, extentOffset: s.start + conv.length),
      );
    }
    _focus.requestFocus();
  }

  void _wrap(String mark) {
    final c = widget.controller;
    final s = _sel;
    final part = s.textInside(c.text);
    final String text;
    final TextSelection sel;
    final before = s.start >= mark.length ? c.text.substring(s.start - mark.length, s.start) : '';
    final after = s.end + mark.length <= c.text.length ? c.text.substring(s.end, s.end + mark.length) : '';
    if (before == mark && after == mark) {
      // Already marked: take the marks off.
      text = c.text.replaceRange(s.start - mark.length, s.end + mark.length, part);
      sel = TextSelection(baseOffset: s.start - mark.length, extentOffset: s.end - mark.length);
    } else {
      text = c.text.replaceRange(s.start, s.end, '$mark$part$mark');
      sel = TextSelection(baseOffset: s.start + mark.length, extentOffset: s.end + mark.length);
    }
    c.value = TextEditingValue(text: text, selection: sel);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    Widget btn(String key, String tip, Widget label, VoidCallback onTap, {bool on = false}) => Tooltip(
      message: tip,
      child: Material(
        color: on ? C.tealSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          key: ValueKey('fmt-$key'),
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Container(
            width: 30,
            height: 26,
            alignment: Alignment.center,
            child: DefaultTextStyle.merge(style: TextStyle(color: on ? C.tealDark : C.muted, fontSize: 14), child: label),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (widget.rich) ...[
              btn('b', 'Bold', const Text('B', style: TextStyle(fontWeight: FontWeight.w800)), () => _wrap('**')),
              btn('i', 'Italic', const Text('I', style: TextStyle(fontStyle: FontStyle.italic, fontWeight: FontWeight.w600)), () => _wrap('*')),
              btn('u', 'Underline', const Text('U', style: TextStyle(decoration: TextDecoration.underline, fontWeight: FontWeight.w600)), () => _wrap('__')),
              const SizedBox(width: 6),
            ],
            btn('sup', 'Superscript: select text and press, or press and type (x²)', const Text('x²'), () => _script(Script.sup), on: _mode == Script.sup),
            btn('sub', 'Subscript: select text and press, or press and type (CO₂)', const Text('x₂'), () => _script(Script.sub), on: _mode == Script.sub),
            if (_mode != null) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _mode == Script.sup ? 'Typing superscript · press x² again to stop' : 'Typing subscript · press x₂ again to stop',
                  style: const TextStyle(fontSize: 11, color: C.tealText),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        TextField(
          controller: widget.controller,
          focusNode: _focus,
          autofocus: widget.autofocus,
          maxLines: widget.maxLines,
          minLines: widget.minLines,
          onSubmitted: widget.onSubmitted,
          inputFormatters: [_ScriptTyping(() => _mode)],
          decoration: InputDecoration(hintText: widget.hintText),
        ),
      ],
    );
  }
}
