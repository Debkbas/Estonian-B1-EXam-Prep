import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/l10n.dart';
import '../../domain/milestones.dart';
import '../../theme/tokens.dart';

({IconData icon, String title, String how}) _about(Milestone m, L10n l) =>
    switch (m) {
      Milestone.conversation => (
          icon: Icons.forum,
          title: l.t('First conversation', 'Esimene vestlus'),
          how: l.t('$conversationReplies replies in one day in the speech studio',
              '$conversationReplies vastust ühel päeval kõnestuudios'),
        ),
      Milestone.speakingExam => (
          icon: Icons.record_voice_over,
          title: l.t('First full speaking exam', 'Esimene suuline proovieksam'),
          how: l.t('Both tasks, to the end', 'Mõlemad ülesanded lõpuni'),
        ),
      Milestone.mockPassed => (
          icon: Icons.task_alt,
          title: l.t('A mock section at 60%', 'Proovieksami osa 60%'),
          how: l.t('Listening or reading, in the exam vault',
              'Kuulamine või lugemine, eksami varamus'),
        ),
      Milestone.a2 => (
          icon: Icons.terrain,
          title: l.t('A2 chapters done', 'A2 peatükid tehtud'),
          how: l.t('Every Keeleklikk chapter', 'Kõik Keeleklikki peatükid'),
        ),
      Milestone.realLife => (
          icon: Icons.storefront,
          title: l.t('First real-life mission', 'Esimene päris missioon'),
          how: l.t('Estonian outside the app, from the missions',
              'Eesti keel väljaspool äppi'),
        ),
      Milestone.missedDay => (
          icon: Icons.local_fire_department,
          title: l.t('A missed day, streak intact', 'Vahepäev, seeria kestab'),
          how: l.t('One missed day a week does not break it',
              'Üks vahele jäänud päev nädalas ei katkesta'),
        ),
      Milestone.registered => (
          icon: Icons.how_to_reg,
          title: l.t('Exam registered', 'Eksamile registreeritud'),
          how: l.t('Tap the exam date at the top once you have signed up',
              'Puuduta eksami kuupäeva, kui oled registreerunud'),
        ),
    };

/// Home screen card: the milestones at a glance, and last week.
class MilestonesCard extends StatelessWidget {
  final Map<Milestone, DateTime> earned;
  final Postcard? postcard;
  final RadaTokens tokens;
  final L10n l;

  const MilestonesCard({
    super.key,
    required this.earned,
    required this.postcard,
    required this.tokens,
    required this.l,
  });

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final card = postcard;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        InkWell(
          onTap: () => _details(context),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                child: Text(l.t('Milestones', 'Verstapostid'),
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              for (final m in Milestone.values)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: _dot(m, 23),
                ),
            ]),
          ),
        ),
        if (card != null) ...[
          Divider(height: 1, color: t.surfaceAlt),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(children: [
              Icon(Icons.mail_outline, color: t.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    '${l.t('Week ${card.week}', 'Nädal ${card.week}')} · ${card.minutes} min'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) =>
                            PostcardScreen(card: card, tokens: t, l: l))),
                child: Text(l.short('Postcard', 'Postkaart')),
              ),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _dot(Milestone m, double size) {
    final on = earned.containsKey(m);
    return Tooltip(
      message: _about(m, l).title,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? tokens.accent : tokens.surface),
        child: Icon(_about(m, l).icon,
            size: size * .58,
            color: on
                ? tokens.surface
                : tokens.textSecondary.withValues(alpha: .6)),
      ),
    );
  }

  void _details(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final m in Milestone.values)
                ListTile(
                  leading: _dot(m, 36),
                  title: Text(_about(m, l).title),
                  subtitle: Text(switch (earned[m]) {
                    final d? => '${d.day}.${d.month}.${d.year}',
                    null => _about(m, l).how,
                  }),
                ),
            ]),
          ),
        ),
      );
}

typedef SharePicture = Future<void> Function(Uint8List png, String name);

Future<void> _sharePicture(Uint8List png, String name) async {
  final file = File('${(await getTemporaryDirectory()).path}/$name');
  await file.writeAsBytes(png);
  await SharePlus.instance
      .share(ShareParams(files: [XFile(file.path, mimeType: 'image/png')]));
}

/// The week as a picture to keep or share (spec §8.3).
class PostcardScreen extends StatefulWidget {
  final Postcard card;
  final RadaTokens tokens;
  final L10n l;
  final SharePicture share;

  const PostcardScreen({
    super.key,
    required this.card,
    required this.tokens,
    required this.l,
    this.share = _sharePicture,
  });

  @override
  State<PostcardScreen> createState() => _PostcardScreenState();
}

class _PostcardScreenState extends State<PostcardScreen> {
  final _picture = GlobalKey();
  bool _busy = false;
  String? _error;

  Future<void> _share() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final box = _picture.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await widget.share(
          png!.buffer.asUint8List(), 'rada-week-${widget.card.week}.png');
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    return Scaffold(
      appBar: AppBar(title: Text(l.t('Postcard', 'Postkaart'))),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            RepaintBoundary(key: _picture, child: _card(context)),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.ios_share, size: 18),
              label: Text(l.short('Share', 'Jaga')),
              onPressed: _busy ? null : _share,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    '${l.t('Could not share', 'Jagamine ebaõnnestus')}: $_error',
                    style: TextStyle(color: widget.tokens.warning)),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _card(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final c = widget.card;
    final quiet = TextStyle(color: t.textSecondary, fontSize: 13);

    Widget number(int n, String label) => Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$n',
                    style: TextStyle(
                        color: t.accent,
                        fontSize: 34,
                        height: 1.1,
                        fontWeight: FontWeight.w600)),
                Text(label, style: quiet),
              ]),
        );

    return Container(
      width: 328,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(t.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(alignment: WrapAlignment.spaceBetween, children: [
              Text(l.t('Week ${c.week}', 'Nädal ${c.week}'),
                  style: TextStyle(
                      color: t.textPrimary, fontWeight: FontWeight.w600)),
              Text(c.dates, style: quiet),
            ]),
          ),
          const SizedBox(height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            number(c.minutes, l.t('minutes', 'minutit')),
            number(c.streak, l.t('day streak', 'päeva järjest')),
            number(c.newWords, l.t('new words', 'uut sõna')),
          ]),
          if (c.et != null) ...[
            const SizedBox(height: 16),
            Divider(height: 1, color: t.textSecondary.withValues(alpha: .3)),
            const SizedBox(height: 16),
            Text(c.et!,
                style: TextStyle(
                    color: t.textPrimary, fontSize: 20, height: 1.35)),
            if (c.en != null) ...[
              const SizedBox(height: 4),
              Text(c.en!, style: quiet),
            ],
          ],
          const SizedBox(height: 16),
          Text('Rada', style: TextStyle(color: t.accent, fontSize: 13)),
        ],
      ),
    );
  }
}
