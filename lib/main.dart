import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'drafts.dart';
import 'catalog.dart';
import 'scene.dart';
import 'ui.dart';
import 'editor.dart';
import 'fonts.dart';
import 'online.dart';

final library = Provider<Drafts>((_) => throw StateError('Missing library'));
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Drafts(await getApplicationSupportDirectory());
  LicenseRegistry.addLicense(() async* {
    for (final f in fonts) {
      yield LicenseEntryWithLineBreaks([
        f,
      ], await rootBundle.loadString('assets/fonts/$f/OFL.txt'));
    }
    yield LicenseEntryWithLineBreaks([
      'FlowFrame',
    ], await rootBundle.loadString('LICENSE'));
  });
  runApp(
    ProviderScope(
      overrides: [library.overrideWithValue(store)],
      child: const Studio(),
    ),
  );
}

class Studio extends StatelessWidget {
  const Studio({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FlowFrame',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      fontFamily: 'Manrope',
      scaffoldBackgroundColor: const Color(0xff101113),
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
      ).copyWith(primary: accent, onPrimary: Colors.black, surface: surface),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xff101113),
        foregroundColor: Colors.white,
        scrolledUnderElevation: 0,
      ),
    ),
    home: const Home(),
  );
}

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _Home();
}

class _Home extends ConsumerState<Home> {
  Drafts get db => ref.read(library);
  List<Project> drafts = [];
  Set<String> favorites = {};
  String filter = 'Explore';
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final docs = await db.list(), stars = await db.favorites();
    if (mounted) {
      setState(() {
        drafts = docs;
        favorites = stars;
      });
    }
  }

  Future<void> open(Project doc, [String? mode]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Editor(doc, db, mode: mode)),
    );
    if (mounted) await refresh();
  }

  Future<void> create([String? mode]) async {
    int count = mode == 'Grid'
        ? 1
        : mode == 'Panorama'
        ? 3
        : 5;
    String ratio = '4:5';
    final doc = await sheet<Project>(context, mode ?? 'New carousel', [
      StatefulBuilder(
        builder: (ctx, update) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final r in heights.keys)
                  ChoiceChip(
                    label: Text(r),
                    selected: ratio == r,
                    onSelected: (_) => update(() => ratio = r),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '$count ${count == 1 ? "slide" : "slides"}   ·   1080 × ${heights[ratio]} px',
            ),
            Slider(
              value: count.toDouble(),
              min: 1,
              max: 20,
              divisions: 19,
              onChanged: (v) => update(() => count = v.round()),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, Project.blank(count, ratio)),
              child: const Text('Start creating'),
            ),
          ],
        ),
      ),
    ]);
    if (doc != null && mounted) await open(doc, mode);
  }

  @override
  Widget build(BuildContext context) {
    final ids = [for (int k = 0; k < 100; k++) k % 10 * 10 + k ~/ 10]
        .where(
          (i) =>
              filter == 'Explore' ||
              filter == categories[i ~/ 10] ||
              filter == 'Saved' && favorites.contains('$i'),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'FlowFrame',
          style: TextStyle(
            fontFamily: 'SpaceGrotesk',
            fontWeight: FontWeight.w800,
            fontSize: 27,
            letterSpacing: -1.4,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Community and publishing',
            icon: const Icon(Icons.public),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => OnlinePage(
                  onUse: (doc) {
                    Navigator.pop(context);
                    open(doc);
                  },
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'About',
            icon: const Icon(Icons.info_outline),
            onPressed: () => showAboutDialog(
              context: context,
              applicationName: 'FlowFrame',
              applicationVersion: '0.1.0',
              applicationLegalese: 'AGPL-3.0-only · Offline by default',
            ),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Material(
                    color: accent,
                    borderRadius: BorderRadius.circular(25),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(25),
                      onTap: () => create(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 23,
                        ),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'New carousel',
                                style: TextStyle(
                                  color: Colors.black,
                                  fontSize: 27,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1,
                                ),
                              ),
                            ),
                            Container(
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black,
                              ),
                              padding: const EdgeInsets.all(9),
                              child: const Icon(Icons.add, color: accent),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (final name in ['Panorama', 'Grid'])
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: name == 'Grid' ? 0 : 10,
                            ),
                            child: FilledButton.tonalIcon(
                              onPressed: () => create(name),
                              icon: Icon(
                                name == 'Grid'
                                    ? Icons.grid_view
                                    : Icons.panorama_outlined,
                              ),
                              label: Text(name),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (drafts.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    const Text(
                      'Recent projects',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 115,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: drafts.length,
                        separatorBuilder: (_, i) => const SizedBox(width: 12),
                        itemBuilder: (_, i) {
                          final d = drafts[i],
                              cover = File(
                                '${db.folder(drafts[i].id).path}/cover.png',
                              );
                          return GestureDetector(
                            onTap: () => open(d),
                            onLongPress: () async {
                              if (await confirm(
                                context,
                                'Delete ${d.name}?',
                                'This removes the draft and its imported media.',
                              )) {
                                await db.remove(d.id);
                                await refresh();
                              }
                            },
                            child: SizedBox(
                              width: 100,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: cover.existsSync()
                                          ? Image.file(
                                              cover,
                                              key: ValueKey(
                                                cover.lastModifiedSync(),
                                              ),
                                              width: 100,
                                              fit: BoxFit.cover,
                                            )
                                          : SlideThumb(d),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(d.name, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  const Text(
                    'Templates',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  rail([
                    for (final cat in ['Explore', 'Saved', ...categories])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: filter == cat,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => filter = cat),
                          label: Text(cat),
                        ),
                      ),
                  ]),
                  if (ids.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 30),
                      child: Text('Tap a heart to save your favorite designs.'),
                    ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 265,
                mainAxisSpacing: 16,
                crossAxisSpacing: 12,
                childAspectRatio: .68,
              ),
              itemCount: ids.length,
              itemBuilder: (_, k) {
                final i = ids[k], p = preset(i);
                return GestureDetector(
                  onTap: () => open(preset(i), 'Template'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(17),
                              child: SlideThumb(poster(p, i)),
                            ),
                            Positioned(
                              right: 3,
                              bottom: 43,
                              child: IconButton.filledTonal(
                                tooltip: 'Favorite',
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.black54,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () async {
                                  await db.favorite(
                                    '$i',
                                    !favorites.contains('$i'),
                                  );
                                  await refresh();
                                },
                                icon: Icon(
                                  favorites.contains('$i')
                                      ? Icons.favorite
                                      : Icons.favorite_border,
                                  size: 18,
                                ),
                              ),
                            ),
                            Positioned(
                              left: 10,
                              bottom: 10,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    '${p.layers.where((p) => p.kind == "slot").length} photos · ${p.slides} slides',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
