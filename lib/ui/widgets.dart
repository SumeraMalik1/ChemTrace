import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Icons named as in the design.
IconData glyph(String name) => switch (name) {
  'home' => Icons.home_outlined,
  'plus' => Icons.add,
  'flask' => Icons.science_outlined,
  'file' => Icons.description_outlined,
  'bell' => Icons.notifications_none,
  'inbox' => Icons.inbox_outlined,
  'lab' => Icons.biotech_outlined,
  'search' => Icons.manage_search,
  'board' => Icons.dashboard_outlined,
  'tune' => Icons.tune,
  'review' => Icons.rate_review_outlined,
  'users' => Icons.group_outlined,
  'check' => Icons.check_circle_outline,
  'send' => Icons.send_outlined,
  'upload' => Icons.upload_file_outlined,
  'message' => Icons.chat_bubble_outline,
  'history' => Icons.history,
  'sync' => Icons.sync,
  'help' => Icons.help_outline,
  'logout' => Icons.logout,
  'download' => Icons.download_outlined,
  'attach' => Icons.attach_file,
  'lock' => Icons.lock_outline,
  'shield' => Icons.shield_outlined,
  _ => Icons.circle_outlined,
};

/// White rounded card used for every section.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.color, this.border});
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final Border? border;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    // A Material (not a coloured box) so list tiles inside show their ink.
    child: Material(
      color: color ?? Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: (border ?? Border.all(color: C.line)).top,
      ),
      child: Padding(padding: padding, child: child),
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(this.text, this.tone, {super.key, this.small = false});
  final String text;
  final Tone tone;
  final bool small;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: small ? 8 : 10, vertical: small ? 2 : 3),
    decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(20)),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: tone.fg, fontSize: small ? 11 : 12, fontWeight: FontWeight.w700),
    ),
  );
}

Tone extTone(String ext) => switch (ext.toLowerCase()) {
  'png' || 'jpg' || 'jpeg' || 'gif' || 'tif' || 'tiff' => Tone.purple,
  'pdf' => Tone.red,
  'doc' || 'docx' => Tone.docBlue,
  'xls' || 'xlsx' || 'csv' => Tone.green,
  _ => Tone.grey,
};

String extOf(String name) => name.contains('.') ? name.split('.').last.toUpperCase() : 'FILE';

class FileBadge extends StatelessWidget {
  const FileBadge(this.name, {super.key, this.big = false});
  final String name;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final e = extOf(name);
    final t = extTone(e);
    return Container(
      constraints: BoxConstraints(minWidth: big ? 48 : 40),
      height: big ? 48 : 22,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(big ? 10 : 6)),
      child: Text(
        e.length > 5 ? e.substring(0, 5) : e,
        style: TextStyle(color: t.fg, fontSize: big ? 11 : 10, fontWeight: FontWeight.w800, letterSpacing: .4),
      ),
    );
  }
}

/// A file row: badge, name, extra line and buttons.
class FileRow extends StatelessWidget {
  const FileRow({super.key, required this.name, this.sub, this.trailing = const [], this.onOpen, this.highlight = false});
  final String name;
  final String? sub;
  final List<Widget> trailing;
  final VoidCallback? onOpen;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        FileBadge(name),
        const SizedBox(width: 10),
        Expanded(
          child: InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: onOpen == null ? C.ink : C.tealText),
                  ),
                  if (sub != null && sub!.isNotEmpty) Text(sub!, style: tiny),
                  if (highlight) const Padding(padding: EdgeInsets.only(top: 2), child: Pill('Updated', Tone.orange, small: true)),
                ],
              ),
            ),
          ),
        ),
        ...trailing,
      ],
    ),
  );
}

/// Clickable number tile on Home.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.icon, required this.tone, required this.n, required this.label, required this.sub, this.onTap});
  final String icon;
  final Tone tone;
  final int n;
  final String label;
  final String sub;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: C.line),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(10)),
              child: Icon(glyph(icon), size: 20, color: tone.fg),
            ),
            const SizedBox(height: 8),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: n.toDouble()),
              duration: const Duration(milliseconds: 500),
              builder: (_, v, _) => Text('${v.round()}', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w600, height: 1)),
            ),
            const SizedBox(height: 6),
            Text(label, style: label_),
            const SizedBox(height: 2),
            Text(sub, style: tiny),
          ],
        ),
      ),
    ),
  );
}

const label_ = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

/// Responsive grid: as many columns of at least [minWidth] as fit.
class AutoGrid extends StatelessWidget {
  const AutoGrid({super.key, required this.children, this.minWidth = 190, this.gap = 14});
  final List<Widget> children;
  final double minWidth;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cols = ((c.maxWidth + gap) / (minWidth + gap)).floor().clamp(1, children.isEmpty ? 1 : children.length);
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final ch in children) SizedBox(width: w, child: ch)],
      );
    },
  );
}

class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.title, {super.key, this.sub, this.actions = const []});
  final String title;
  final String? sub;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.end,
    runSpacing: 10,
    spacing: 12,
    children: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: h1),
          if (sub != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(sub!, style: const TextStyle(color: C.muted, fontSize: 14)),
            ),
        ],
      ),
      if (actions.isNotEmpty) Wrap(spacing: 10, runSpacing: 10, children: actions),
    ],
  );
}

class Empty extends StatelessWidget {
  const Empty(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(text, style: small),
  );
}

/// Label above a field.
class Field extends StatelessWidget {
  const Field(this.text, {super.key, required this.child, this.hint});
  final String text;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text.rich(
        TextSpan(
          text: text,
          style: label,
          children: [
            if (hint != null)
              TextSpan(
                text: '  $hint',
                style: const TextStyle(fontWeight: FontWeight.w400, color: C.muted, fontSize: 13),
              ),
          ],
        ),
      ),
      const SizedBox(height: 6),
      child,
    ],
  );
}

/// A dropdown that looks like the design's select boxes.
class Select<T> extends StatelessWidget {
  const Select({super.key, required this.value, required this.items, required this.onChanged, this.width});
  final T? value;
  final List<(T, String)> items;
  final ValueChanged<T?> onChanged;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final has = items.any((i) => i.$1 == value);
    final w = DropdownButtonFormField<T>(
      initialValue: has ? value : null,
      key: ValueKey('$value-${items.length}'),
      isExpanded: true,
      items: [
        for (final i in items)
          DropdownMenuItem(
            value: i.$1,
            child: Text(i.$2, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
      borderRadius: BorderRadius.circular(10),
    );
    return width == null ? w : SizedBox(width: width, child: w);
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 36, this.color = C.teal});
  final String name;
  final double size;
  final Color color;

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return parts.take(2).map((w) => w[0].toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: Text(
      initials(name),
      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * .36),
    ),
  );
}

/// Simple table in the design's style.
class DataBox extends StatelessWidget {
  const DataBox({super.key, required this.headers, required this.rows, this.flex});
  final List<String> headers;
  final List<List<Widget>> rows;
  final List<int>? flex;

  @override
  Widget build(BuildContext context) {
    final f = flex ?? List.filled(headers.length, 1);
    Widget line(List<Widget> cells, {bool head = false, bool last = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: head ? C.bgTable : Colors.white,
        border: last ? null : Border(bottom: BorderSide(color: head ? C.line : C.line2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              flex: f[i],
              child: Padding(padding: const EdgeInsets.only(right: 10), child: cells[i]),
            ),
        ],
      ),
    );
    final table = Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: C.line),
      ),
      child: Column(
        children: [
          line([
            for (final h in headers)
              Text(
                h,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.muted),
              ),
          ], head: true),
          for (var i = 0; i < rows.length; i++) line(rows[i], last: i == rows.length - 1),
        ],
      ),
    );
    // On a phone each row becomes a card: the first cell is its title and
    // the other cells are listed under their column names.
    Widget card(List<Widget> cells) => Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: C.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cells.isNotEmpty) cells.first,
          for (var i = 1; i < cells.length; i++) ...[
            const SizedBox(height: 10),
            Text(
              i < headers.length ? headers[i] : '',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: C.faint, letterSpacing: .3),
            ),
            const SizedBox(height: 3),
            cells[i],
          ],
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= 560 ? table : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final r in rows) card(r)]),
    );
  }
}

/// Fades and slides a screen in, as in the design.
class FadeUp extends StatelessWidget {
  const FadeUp({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOut,
    builder: (_, v, c) => Opacity(
      opacity: v,
      child: Transform.translate(offset: Offset(0, 8 * (1 - v)), child: c),
    ),
    child: child,
  );
}

/// Progress dots for one test: With mentor → At laboratory → Results.
class StageTrack extends StatelessWidget {
  const StageTrack(this.stage, {super.key});
  final int stage;

  @override
  Widget build(BuildContext context) {
    Widget dot(bool on, int i) => Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? Tone.stages[i].strong : Colors.white,
        border: on ? null : Border.all(color: C.field, width: 2),
      ),
    );
    Widget line(bool on) => Container(width: 30, height: 3, margin: const EdgeInsets.symmetric(horizontal: 3), color: on ? Tone.green.strong : C.line);
    return Row(mainAxisSize: MainAxisSize.min, children: [dot(true, stage), line(stage >= 1), dot(stage >= 1, stage), line(stage >= 2), dot(stage >= 2, 2)]);
  }
}

/// Little tick box used in the design.
class Tick extends StatelessWidget {
  const Tick(this.on, {super.key, this.size = 20});
  final bool on;
  final double size;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 120),
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: on ? C.teal : Colors.white,
      borderRadius: BorderRadius.circular(5),
      border: on ? null : Border.all(color: const Color(0xFF9AA49F), width: 2),
    ),
    child: on ? Icon(Icons.check, size: size * .7, color: Colors.white) : null,
  );
}

/// A pill button that can be on or off (test pickers).
class ToggleChip extends StatelessWidget {
  const ToggleChip({super.key, required this.text, required this.on, required this.onTap});
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    toggled: on,
    child: Material(
      color: on ? C.tealSoft : Colors.white,
      shape: StadiumBorder(side: BorderSide(color: on ? C.teal : C.field, width: 1.5)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (on)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(Icons.check, size: 16, color: C.tealDark),
                ),
              Text(
                text,
                style: TextStyle(fontSize: 13, color: on ? C.tealDark : C.ink2, fontWeight: on ? FontWeight.w700 : FontWeight.w400),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget gap(double h) => SizedBox(height: h, width: h);
