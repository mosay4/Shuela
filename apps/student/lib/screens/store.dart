// «المتجر»: tools, skills and subscriptions as a card grid, and «أدواتي» beside it. A tool's page shows
// what it does (video, pictures, what you get) and is bought exactly like a course.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import 'package:video_player/video_player.dart';
import '../core/app_state.dart';
import 'auth.dart';
import 'checkout.dart';
import 'home.dart';
import 'my_tools.dart';
import 'shell.dart';

class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key});
  @override
  State<StoreScreen> createState() => StoreScreenState();
}

class StoreScreenState extends State<StoreScreen> {
  bool _mine = false;
  void show(bool mine) { if (mounted && mine != _mine) setState(() => _mine = mine); }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final tools = app.tools;
    return Column(children: [
      SafeArea(bottom: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.t('store.title'), style: context.tt.headlineSmall?.copyWith(fontSize: 26, height: 1.3)),
            Text(s.t('store.subtitle'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 13.5)),
          ])),
        ]),
      )),
      PillTabs<bool>(items: const [false, true], selected: _mine, onSelect: show, label: (m) => s.t(m ? 'store.my_tools' : 'store.all')),
      const SizedBox(height: 6),
      Expanded(child: _mine ? const MyToolsList() : DotsRefresh(
        onRefresh: () => Future.wait([app.refreshCatalog(), app.refreshHome()]),
        child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), slivers: [
          if (tools.isEmpty) SliverFillRemaining(hasScrollBody: false, child: Padding(padding: const EdgeInsets.only(bottom: 110), child: StateView(kind: StateKind.empty, message: s.t('store.empty'))))
          else SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 130), child: ToolGrid(tools: tools))),
        ]),
      )),
    ]);
  }
}

/// Cards of a row share one height; two a row on phones.
class ToolGrid extends StatelessWidget {
  const ToolGrid({super.key, required this.tools});
  final List<Map<String, dynamic>> tools;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = (c.maxWidth / 260).round().clamp(2, 4);
        return Column(children: [
          for (var i = 0; i < tools.length; i += cols)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var j = i; j < i + cols; j++) ...[
                  if (j > i) const SizedBox(width: 12),
                  Expanded(child: j >= tools.length ? const SizedBox() : ToolCard(tool: tools[j])),
                ],
              ])),
            ),
        ]);
      });
}

class ToolCover extends StatelessWidget {
  const ToolCover({super.key, required this.tool, this.w = 480});
  final Map tool;
  final int w;
  @override
  Widget build(BuildContext context) {
    final fallback = DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd, colors: [context.cs.primary.withValues(alpha: 0.92), const Color(0xFF2B0000)])),
      child: Center(child: Icon(tool['kind'] == 'service' ? Icons.key_rounded : Icons.extension_rounded, color: Colors.white, size: 44)),
    );
    return tool['cover'] == null ? fallback : NetPicture(context.app.media(tool['cover'] as String, w: w), fallback: fallback);
  }
}

class ToolCard extends StatelessWidget {
  const ToolCard({super.key, required this.tool});
  final Map<String, dynamic> tool;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final id = tool['id'] as String;
    final price = displayPrice(tool);
    final off = (price?.value['discountPct'] as int?) ?? 0;
    final owned = app.ownsTool(id), waiting = app.toolOrder(id) != null;
    return GlassCard(
      padding: EdgeInsets.zero, radius: 22,
      color: context.isDark ? null : Colors.white,
      onTap: () => go(context, ToolScreen(toolId: id)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(aspectRatio: 1.05, child: Stack(fit: StackFit.expand, children: [
          ToolCover(tool: tool),
          if (tool['hasDemo'] == true) const Center(child: _PlayDot(size: 42)),
          if (off > 0 && !owned) PositionedDirectional(top: 9, start: 9, child: Tag('${s.t('home.discount')} $off%', solid: true)),
        ])),
        Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.pick(tool['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.35)),
          if (s.pick(tool['card']).isNotEmpty) ...[const SizedBox(height: 3), Text(s.pick(tool['card']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 12.5, height: 1.5))],
          const Spacer(), const SizedBox(height: 10),
          Row(children: [
            if (owned) Tag(s.t('store.owned'), color: context.pal.success, icon: Icons.check_rounded)
            else if (waiting) Tag(s.t('home.pending_short'), color: context.pal.notice)
            else if (price != null) _PriceFlag(money(price.value['price'] as int, price.key, ar: s.ar)),
            const Spacer(),
            Icon(tool['kind'] == 'service' ? Icons.key_rounded : Icons.extension_rounded, size: 18, color: context.pal.muted),
          ]),
        ]))),
      ]),
    );
  }
}

/// The price on a small flag with a notched end, in the brand's red.
class _PriceFlag extends StatelessWidget {
  const _PriceFlag(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => ClipPath(
        clipper: _FlagClip(Directionality.of(context) == TextDirection.rtl),
        child: Container(
          color: context.cs.primary, padding: const EdgeInsetsDirectional.fromSTEB(11, 4, 20, 4),
          child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15, height: 1.4)),
        ),
      );
}

class _FlagClip extends CustomClipper<Path> {
  const _FlagClip(this.rtl);
  final bool rtl;
  @override
  Path getClip(Size s) {
    final p = Path()..moveTo(0, 0)..lineTo(s.width, 0)..lineTo(s.width - 8, s.height / 2)..lineTo(s.width, s.height)..lineTo(0, s.height)..close();
    return rtl ? p.transform((Matrix4.identity()..translateByDouble(s.width, 0, 0, 1)..scaleByDouble(-1, 1, 1, 1)).storage) : p;
  }
  @override
  bool shouldReclip(_FlagClip old) => old.rtl != rtl;
}

class _PlayDot extends StatelessWidget {
  const _PlayDot({this.size = 62});
  final double size;
  @override
  Widget build(BuildContext context) => Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: 0.5), border: Border.all(color: Colors.white70, width: 1.4)), child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: size * 0.6));
}

void buyTool(BuildContext context, Map tool) {
  if (!AppState.I.signedIn) { showToast(context, context.t('auth.guest_gate_body')); go(context, const LoginScreen()); return; }
  final id = tool['id'] as String;
  final order = AppState.I.toolOrder(id);
  if (AppState.I.ownsTool(id)) { Shell.open(Shell.store, myTools: true); }
  else if (order != null && order['status'] == 'reupload_requested') { openOrderSheet(context, tool, order); }
  else if (order != null) { showToast(context, context.t('store.bought')); }
  else { openCheckout(context, tool, tool: true); }
}

class ToolScreen extends StatefulWidget {
  const ToolScreen({super.key, required this.toolId});
  final String toolId;
  @override
  State<ToolScreen> createState() => _ToolScreenState();
}

class _ToolScreenState extends State<ToolScreen> {
  Map<String, dynamic>? _d;
  Object? _err;
  int _pic = 0;

  @override
  void initState() { super.initState(); AppState.I.liveTick.addListener(_load); _load(); }
  @override
  void dispose() { AppState.I.liveTick.removeListener(_load); super.dispose(); }

  Future<void> _load() async {
    try {
      final r = await AppState.I.api.get('/api/v1/tools/${widget.toolId}');
      if (mounted) setState(() { _d = (r as Map).cast<String, dynamic>(); _err = null; });
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final d = _d ?? app.tool(widget.toolId);
    if (d == null) return Scaffold(appBar: const ShuelaTopBar(title: ''), body: _err != null ? StateView(kind: StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: LoadingDots()));
    final price = displayPrice(d);
    final off = (price?.value['discountPct'] as int?) ?? 0;
    final owned = app.ownsTool(widget.toolId), order = app.toolOrder(widget.toolId);
    final features = ((d['features'] as List?) ?? const []);
    final gallery = ((d['gallery'] as List?) ?? const []).cast<String>();
    final about = s.pick(d['summary']);
    final demo = d['demo'] as String?;
    final service = d['kind'] == 'service';
    return Scaffold(
      appBar: ShuelaTopBar(title: s.t('store.details')),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 30),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: demo != null ? DemoVideo(url: app.media(demo), poster: ToolCover(tool: d, w: 960)) : AspectRatio(aspectRatio: 1.25, child: ToolCover(tool: d, w: 960)),
          ),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Tag(s.t(service ? 'store.service' : 'store.skill'), icon: service ? Icons.key_rounded : Icons.extension_rounded),
            if (off > 0 && !owned) Tag('${s.t('home.discount')} $off%', solid: true),
            if (((d['seats'] as int?) ?? 1) > 1) Tag('${s.t('store.seats_count')}: ${d['seats']}', icon: Icons.groups_2_outlined, color: context.cs.onSurface.withValues(alpha: 0.7)),
          ]),
          const SizedBox(height: 10),
          Text(s.pick(d['title']), style: context.tt.headlineSmall?.copyWith(fontSize: 24, height: 1.4)),
          if (s.pick(d['card']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(s.pick(d['card']), style: context.tt.bodyLarge?.copyWith(color: context.pal.muted, height: 1.6))),
          if (features.isNotEmpty) ...[
            SectionTitle(s.t('store.features'), padding: const EdgeInsets.only(top: 22, bottom: 10)),
            GlassCard(color: context.isDark ? null : Colors.white, child: Column(children: [
              for (final f in features) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.check_circle_rounded, color: context.pal.success, size: 20), const SizedBox(width: 10), Expanded(child: Text(s.pick(f), style: context.tt.bodyLarge?.copyWith(height: 1.5)))])),
            ])),
          ],
          if (gallery.isNotEmpty) ...[
            const SizedBox(height: 20),
            LayoutBuilder(builder: (context, c) => SizedBox(height: c.maxWidth * 0.62, child: PageView.builder(
              controller: PageController(viewportFraction: 0.92), padEnds: false, itemCount: gallery.length, onPageChanged: (i) => setState(() => _pic = i),
              itemBuilder: (context, i) => Padding(padding: const EdgeInsetsDirectional.only(end: 10), child: ClipRRect(borderRadius: BorderRadius.circular(20), child: NetPicture(app.media(gallery[i], w: 960)))),
            ))),
            if (gallery.length > 1) Padding(padding: const EdgeInsets.only(top: 10), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < gallery.length; i++) AnimatedContainer(duration: const Duration(milliseconds: 250), margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _pic ? 20 : 7, height: 7, decoration: BoxDecoration(color: i == _pic ? context.cs.primary : context.cs.onSurface.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(4))),
            ])),
          ],
          if (about.isNotEmpty) ...[
            SectionTitle(s.t('store.about'), padding: const EdgeInsets.only(top: 22, bottom: 8)),
            Text(about, style: context.tt.bodyLarge?.copyWith(height: 1.85)),
          ],
          if (!service) ...[
            const SizedBox(height: 18),
            GlassCard(color: context.cs.primary.withValues(alpha: context.isDark ? 0.16 : 0.05), child: Row(children: [
              Icon(Icons.shield_outlined, color: context.cs.primary, size: 26), const SizedBox(width: 12),
              Expanded(child: Text(s.t('store.note'), style: const TextStyle(height: 1.65, fontSize: 13.5, fontWeight: FontWeight.w600))),
            ])),
          ],
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(color: context.isDark ? const Color(0xFF121215) : Colors.white, border: Border(top: BorderSide(color: context.pal.border))),
        padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(context).bottom),
        child: Row(children: [
          if (price != null && !owned) ...[
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(money(price.value['price'] as int, price.key, ar: s.ar), style: TextStyle(fontSize: 24, height: 1.3, fontWeight: FontWeight.w800, color: priceGreen(context))),
              if (off > 0) Text(money(price.value['compare'] as int, price.key, ar: s.ar), style: TextStyle(color: context.pal.muted, decoration: TextDecoration.lineThrough)),
            ]),
            const SizedBox(width: 18),
          ],
          Expanded(child: owned ? PrimaryButton(label: s.t('store.open_mine'), icon: Icons.folder_open_rounded, onPressed: () => buyTool(context, d))
              : order == null ? PrimaryButton(label: s.t('store.buy_now'), icon: Icons.shopping_bag_rounded, onPressed: price == null ? null : () => buyTool(context, d))
              : order['status'] == 'reupload_requested' ? PrimaryButton(label: s.t('checkout.upload_receipt'), icon: Icons.receipt_long_rounded, onPressed: () => buyTool(context, d))
              : SoftButton(label: s.t('home.pending'), leading: const Icon(Icons.hourglass_top_rounded), onPressed: () => buyTool(context, d))),
        ]),
      ),
    );
  }
}

/// A short public video: a tap plays it in place, the line under it moves through it.
class DemoVideo extends StatefulWidget {
  const DemoVideo({super.key, required this.url, required this.poster});
  final String url;
  final Widget poster;
  @override
  State<DemoVideo> createState() => _DemoVideoState();
}

class _DemoVideoState extends State<DemoVideo> {
  VideoPlayerController? _c;
  bool _busy = false, _failed = false;

  @override
  void dispose() { _c?.dispose(); super.dispose(); }

  Future<void> _start() async {
    if (_busy) return;
    final had = _c;
    if (had != null) { had.value.isPlaying ? await had.pause() : await had.play(); return; }
    setState(() { _busy = true; _failed = false; });
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    try {
      await c.initialize();
      if (!mounted) { await c.dispose(); return; }
      setState(() { _c = c; _busy = false; });
      await c.play();
    } catch (_) {
      await c.dispose();
      if (mounted) setState(() { _busy = false; _failed = true; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    // Tall videos (reels) keep their shape without taking the whole page.
    final ratio = c == null ? 1.25 : math.max(c.value.aspectRatio, 0.8);
    return AnimatedSize(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic, child: AspectRatio(aspectRatio: ratio, child: GestureDetector(
      onTap: _start,
      child: ColoredBox(color: Colors.black, child: Stack(fit: StackFit.expand, children: [
        if (c == null) widget.poster else Center(child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))),
        if (c == null) Center(child: _busy ? const CircularProgressIndicator(color: Colors.white) : const _PlayDot())
        else ValueListenableBuilder(valueListenable: c, builder: (_, v, _) => Center(child: v.isBuffering ? const CircularProgressIndicator(color: Colors.white) : AnimatedOpacity(opacity: v.isPlaying ? 0 : 1, duration: const Duration(milliseconds: 200), child: const _PlayDot()))),
        if (_failed) Align(alignment: Alignment.bottomCenter, child: Container(width: double.infinity, color: Colors.black54, padding: const EdgeInsets.all(8), child: Text(context.t('player.video_error'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)))),
        if (c != null) Align(alignment: Alignment.bottomCenter, child: Directionality(textDirection: TextDirection.ltr, child: VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.only(top: 18), colors: VideoProgressColors(playedColor: context.cs.primary, bufferedColor: Colors.white38, backgroundColor: Colors.white24)))),
      ])),
    )));
  }
}
