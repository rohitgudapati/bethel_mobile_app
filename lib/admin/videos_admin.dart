import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../home/schedule.dart';
import '../widgets/bethel_app_bar.dart';
import 'admin_store.dart';
import 'admin_ui.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The labels an admin can give a video. "sermon" is how the app stores a service or message.
const videoLabels = {
  'sermon': 'Service or message',
  'song': 'Song',
  'testimony': 'Testimony',
  'interview': 'Interview',
  'short': 'Short',
};

/// What a video is: an admin's label first, then what the YouTube sync worked out.
String videoKind(AdminDoc d) {
  final o = d.str('typeOverride');
  return o.isNotEmpty ? o : d.str('kind', d.str('type', 'sermon'));
}

/// The sync wasn't sure and no admin has labelled it yet.
bool videoNeedsLabel(AdminDoc d) => d.str('confidence') == 'unsure' && d.str('typeOverride').isEmpty;

/// Church admin › Videos: the channel's newest videos and what the app thinks each one is.
/// The app reads each video's title, description, tags, YouTube category, length and live time;
/// when those clues disagree the video waits here under "Needs a label" and stays off Home.
/// One tap fixes a label; it never needs code.
class VideosAdminScreen extends StatefulWidget {
  const VideosAdminScreen({super.key});

  @override
  State<VideosAdminScreen> createState() => _VideosAdminScreenState();
}

class _VideosAdminScreenState extends State<VideosAdminScreen> {
  late Future<List<AdminDoc>> _videos = _load();

  Future<List<AdminDoc>> _load() async {
    final all = await AppScope.read(context).repo.admin.list('videos', orderBy: 'publishedAt', descending: true, limit: 40);
    return all.where((d) => !d.flag('removed')).toList();
  }

  Future<void> _edit(AdminDoc d) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _LabelSheet(video: d),
    );
    if (changed == true && mounted) setState(() {
        _videos = _load();
      });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BethelAppBar(title: const Text('Videos')),
        body: FutureBuilder<List<AdminDoc>>(
          future: _videos,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final all = snap.data!;
            final unsure = all.where(videoNeedsLabel).toList();
            final rest = all.where((d) => !videoNeedsLabel(d)).toList();
            Widget row(AdminDoc d, bool last) {
              final when = d.date('publishedAt');
              return AdminRow(
                title: d.str('title'),
                subtitle: [
                  videoLabels[videoKind(d)] ?? 'Service or message',
                  if (d.flag('isStreamRecording')) 'live',
                  if (when != null) '${_months[when.month - 1]} ${when.day} · ${clockTime(when)}',
                  if (d.flag('hidden')) 'hidden from the app',
                ].join(' · '),
                trailing: videoNeedsLabel(d) ? const AdminBadge('Needs a label', warn: true) : null,
                onTap: () => _edit(d),
                last: last,
              );
            }

            return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
              const AdminHint(
                'The app sorts each video by its title, description, tags, YouTube category, length and live time. '
                'Only a recording of a service shows as "Missed it?" on Home; a song shows as "New song". '
                'Tip for uploads: put "Song" in the title or description and choose the Music category.',
              ),
              if (unsure.isNotEmpty) ...[
                const SizedBox(height: 16),
                const AdminEyebrow('Needs a label'),
                AdminCard(children: [for (final (i, d) in unsure.indexed) row(d, i == unsure.length - 1)]),
              ],
              const SizedBox(height: 16),
              const AdminEyebrow('Newest videos'),
              if (rest.isEmpty)
                const Padding(padding: EdgeInsets.all(16), child: Text('No videos yet. They come from the church’s YouTube channel.'))
              else
                AdminCard(children: [for (final (i, d) in rest.indexed) row(d, i == rest.length - 1)]),
            ]);
          },
        ),
      );
}

class _LabelSheet extends StatefulWidget {
  const _LabelSheet({required this.video});
  final AdminDoc video;

  @override
  State<_LabelSheet> createState() => _LabelSheetState();
}

class _LabelSheetState extends State<_LabelSheet> {
  late String _kind = videoKind(widget.video);
  late bool _hidden = widget.video.flag('hidden');
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.read(context).repo.admin.save(
        'videos',
        widget.video.id,
        {'typeOverride': _kind, 'kind': _kind, 'hidden': _hidden},
        summary: 'Labelled “${widget.video.str('title')}” as ${videoLabels[_kind] ?? _kind}${_hidden ? ' (hidden)' : ''}',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = adminError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.video.str('title'), style: t.textTheme.titleMedium, maxLines: 3, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 12),
          const AdminLabel('What is this video?'),
          for (final e in videoLabels.entries)
            RadioListTile<String>(
              key: Key('label-${e.key}'),
              contentPadding: EdgeInsets.zero,
              value: e.key,
              // ignore: deprecated_member_use
              groupValue: _kind,
              // ignore: deprecated_member_use
              onChanged: (v) => setState(() => _kind = v ?? _kind),
              title: Text(e.value),
            ),
          SwitchListTile(
            key: const Key('video-hidden'),
            contentPadding: EdgeInsets.zero,
            value: _hidden,
            onChanged: (v) => setState(() => _hidden = v),
            title: const Text('Hide from the app'),
          ),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: TextStyle(color: t.colorScheme.error))),
          AdminSaveButton(label: 'Save', busy: _busy, onPressed: _save),
        ]),
      ),
    );
  }
}
