import 'paper.dart';
import 'package:material_ui/material_ui.dart';
import 'drafts.dart';
import 'fold.dart';
import 'fonts.dart';
import 'photo_effects.dart';
import 'scene.dart';
import 'ui.dart';

class PersonalStyle {
  final int background, ink;
  final String font, mark;
  final double gap, exposure;
  final PhotoStyle photo;
  const PersonalStyle(
    this.background,
    this.ink,
    this.font,
    this.gap,
    this.exposure,
    this.photo, [
    this.mark = '',
  ]);
  factory PersonalStyle.fromJson(Json j) => PersonalStyle(
    j['background'],
    j['ink'],
    j['font'],
    (j['gap'] as num).toDouble(),
    (j['exposure'] as num).toDouble(),
    PhotoStyle.fromJson(j['photo']),
    j['mark'] ?? '',
  );
  Json toJson() => {
    'background': background,
    'ink': ink,
    'font': font,
    'mark': mark,
    'gap': gap,
    'exposure': exposure,
    'photo': photo.copyWith(paper: photo.paper.reusable).toJson(),
  };
  Project apply(Project doc, Map<String, double> aspects) {
    Paper stamp(Paper target) {
      final paper = photo.paper.onPhoto(target);
      final existing = target.scraps
          .where((s) => s.origin == 'kit')
          .firstOrNull;
      return paper.attach([
        ...target.scraps.where((s) => s.origin != 'kit'),
        if (mark.isNotEmpty)
          (existing ??
                  const Scrap(
                    'badge',
                    origin: 'kit',
                    x: .83,
                    y: .86,
                    size: .23,
                    angle: 0,
                  ))
              .edit({
                'text': mark,
                'ink': ink,
                'color': background,
                'font': font,
              }),
      ]);
    }

    final styled = doc.edit(
      bg: background,
      end: 0,
      layers: [
        for (final p in doc.layers)
          if (p.locked)
            p
          else if (p.kind == 'image')
            p.set(
              photoStyle: photo.copyWith(paper: stamp(p.photoStyle.paper)),
              exposure: exposure,
              filter: 0,
            )
          else if (p.kind == 'text')
            p.set(color: ink, font: font)
          else
            p,
      ],
    );
    return doc.fold == null
        ? styled
        : compose(styled, doc.fold!.edit(gap: gap), aspects);
  }
}

Future<Project?> styleSheet(
  BuildContext context,
  Drafts db,
  Project doc, {
  Map<String, double> aspects = const {},
  String? selected,
  List<int> suggestions = const [],
}) async {
  final Map<String, Json> styles;
  try {
    styles = await db.styles();
  } catch (_) {
    if (context.mounted) {
      message(context, 'Could not open styles. Check storage and try again.');
    }
    return null;
  }
  if (!context.mounted) return null;
  final text = doc.layers.where((p) => p.kind == 'text').firstOrNull;
  final image = doc.layers
      .where(
        (p) => p.kind == 'image' && (selected == null || p.path == selected),
      )
      .firstOrNull;
  final badge = image?.photoStyle.paper.scraps
      .where((s) => s.origin == 'kit')
      .firstOrNull;
  String mark = badge?.text ?? '';
  int bg = doc.bg, ink = badge?.ink ?? text?.color ?? 0xfff6f2ea;
  String font = badge?.font ?? text?.font ?? 'Manrope';
  double gap = doc.fold?.gap ?? 12, exposure = image?.exposure ?? 0;
  PhotoStyle photo = image?.photoStyle ?? const PhotoStyle();
  PersonalStyle current() =>
      PersonalStyle(bg, ink, font, gap, exposure, photo, mark);
  return sheet<Project>(context, 'Personal styles', [
    StatefulBuilder(
      builder: (ctx, refresh) {
        Widget colors(int color, ValueChanged<int> choose) => rail([
          for (final c in {...suggestions, 0xff101010, 0xfff6f2ea, ...palette})
            IconButton(
              tooltip: 'Color #${c.toRadixString(16).substring(2)}',
              icon: CircleAvatar(
                backgroundColor: Color(c),
                child: c == color
                    ? Icon(
                        Icons.check,
                        color: Color(c).computeLuminance() > .4
                            ? Colors.black
                            : Colors.white,
                      )
                    : null,
              ),
              onPressed: () => refresh(() => choose(c)),
            ),
        ]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (styles.isNotEmpty)
              rail([
                for (final entry in styles.entries)
                  InputChip(
                    label: Text(entry.key),
                    onDeleted: () async {
                      try {
                        await db.removeStyle(entry.key);
                        if (ctx.mounted) {
                          refresh(() => styles.remove(entry.key));
                        }
                      } catch (_) {
                        if (ctx.mounted) {
                          message(ctx, 'Could not delete style. Try again.');
                        }
                      }
                    },
                    onPressed: () => refresh(() {
                      final s = PersonalStyle.fromJson(entry.value);
                      mark = s.mark;
                      bg = s.background;
                      ink = s.ink;
                      font = s.font;
                      gap = s.gap;
                      photo = s.photo;
                      exposure = s.exposure;
                    }),
                  ),
              ]),
            ColoredBox(
              color: Color(bg),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  doc.name,
                  style: TextStyle(
                    fontFamily: font,
                    color: Color(ink),
                    fontSize: 24,
                  ),
                ),
              ),
            ),
            Text(
              suggestions.isEmpty
                  ? 'Background'
                  : 'Background · photo colors first',
            ),
            colors(bg, (v) => bg = v),
            const Text('Text color'),
            colors(ink, (v) => ink = v),
            DropdownButton<String>(
              value: font,
              isExpanded: true,
              items: [
                for (final f in {...fonts, font})
                  DropdownMenuItem(
                    value: f,
                    child: Text(f, style: TextStyle(fontFamily: f)),
                  ),
              ],
              onChanged: (v) => refresh(() => font = v!),
            ),
            DropdownButton<String>(
              value: photo.look,
              isExpanded: true,
              items: [
                for (final look in photoLooks)
                  DropdownMenuItem(value: look.id, child: Text(look.name)),
              ],
              onChanged: (v) => refresh(
                () =>
                    photo = PhotoStyle.fromJson({...photo.toJson(), 'look': v}),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () async {
                      final value = await prompt(
                        ctx,
                        'Brand badge',
                        value: mark,
                        limit: 18,
                      );
                      if (value != null && ctx.mounted) {
                        refresh(() => mark = value);
                      }
                    },
                    child: Text(
                      mark.isEmpty ? 'Add brand badge' : 'Badge · $mark',
                    ),
                  ),
                ),
                if (mark.isNotEmpty)
                  IconButton(
                    tooltip: 'Remove badge',
                    onPressed: () => refresh(() => mark = ''),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            if (doc.fold != null)
              Row(
                children: [
                  const Text('Spacing'),
                  Expanded(
                    child: Slider(
                      value: gap,
                      max: 60,
                      divisions: 15,
                      onChanged: (v) => refresh(() => gap = v),
                    ),
                  ),
                ],
              ),
            const Text(
              'Applies background, text and photo settings to unlocked layers. Spacing applies to Magic Fold.',
            ),
            Wrap(
              children: [
                TextButton(
                  onPressed: () async {
                    final name = await prompt(ctx, 'Style name', limit: 32);
                    if (name == null || !ctx.mounted) return;
                    final data = current().toJson();
                    try {
                      await db.saveStyle(name, data);
                      if (ctx.mounted) refresh(() => styles[name] = data);
                    } catch (_) {
                      if (ctx.mounted) {
                        message(ctx, 'Could not save style. Check free space.');
                      }
                    }
                  },
                  child: const Text('Save style'),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.pop(ctx, current().apply(doc, aspects)),
                  child: const Text('Apply'),
                ),
              ],
            ),
          ],
        );
      },
    ),
  ]);
}
