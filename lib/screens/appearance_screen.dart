import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../widgets/bethel_app_bar.dart';

/// More › Appearance (wireframe 14a): text size, bold text and the colour theme. Every change
/// shows straight away, here and on every screen.
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final step = AppState.textSizes.indexOf(state.textSize).clamp(0, AppState.textSizes.length - 1);
    Widget label(String s) => Padding(
          padding: const EdgeInsets.only(top: 28, bottom: 10),
          child: Text(s, style: t.textTheme.labelSmall?.copyWith(letterSpacing: 1.4, fontWeight: FontWeight.w700, color: tk.brassText)),
        );
    return Scaffold(
      appBar: const BethelAppBar(title: Text('Appearance')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        label('TEXT SIZE'),
        Row(children: [
          const ExcludeSemantics(child: Text('A', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
          Expanded(
            child: Slider(
              key: const ValueKey('text-size-slider'),
              value: step.toDouble(),
              max: (AppState.textSizes.length - 1).toDouble(),
              divisions: AppState.textSizes.length - 1,
              label: AppState.textSizeNames[step],
              semanticFormatterCallback: (v) => 'Text size ${AppState.textSizeNames[v.round()]}',
              onChanged: (v) => state.setTextSize(AppState.textSizes[v.round()], save: false),
              onChangeEnd: (v) => state.setTextSize(AppState.textSizes[v.round()]),
            ),
          ),
          const ExcludeSemantics(child: Text('A', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: 4),
        SegmentedButton<double>(
          showSelectedIcon: false,
          segments: [
            for (var i = 0; i < AppState.textSizes.length; i++)
              ButtonSegment(value: AppState.textSizes[i], label: FittedBox(child: Text(AppState.textSizeNames[i]))),
          ],
          selected: {AppState.textSizes[step]},
          onSelectionChanged: (s) => state.setTextSize(s.first),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          key: const ValueKey('bold-text'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Bold text'),
          subtitle: const Text('Thicker letters everywhere in the app'),
          value: state.boldText,
          onChanged: state.setBoldText,
        ),
        label('PREVIEW'),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: tk.hairline)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('VERSE OF THE DAY', style: t.textTheme.labelSmall?.copyWith(letterSpacing: 1.4, fontWeight: FontWeight.w700, color: tk.brassText)),
            const SizedBox(height: 8),
            Text('“The Lord is my shepherd; I shall not want.”', style: t.textTheme.headlineSmall?.copyWith(fontFamily: 'Newsreader', height: 1.35)),
            const SizedBox(height: 8),
            Text('Psalm 23:1', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ]),
        ),
        const SizedBox(height: 10),
        Text('Changes every screen straight away. It adds to your phone’s own text size.',
            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        label('THEME'),
        SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: FittedBox(child: Text('Match phone'))),
            ButtonSegment(value: ThemeMode.light, label: FittedBox(child: Text('Light'))),
            ButtonSegment(value: ThemeMode.dark, label: FittedBox(child: Text('Dark'))),
          ],
          selected: {state.themeMode},
          onSelectionChanged: (s) => state.setThemeMode(s.first),
        ),
      ]),
    );
  }
}
