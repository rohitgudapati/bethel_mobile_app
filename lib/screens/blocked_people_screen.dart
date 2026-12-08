import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/bethel_ui.dart';

/// You › Blocked people: whose comments and prayer requests this member chose not to see.
class BlockedPeopleScreen extends StatelessWidget {
  const BlockedPeopleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final people = state.blockedPeople.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Blocked people')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        Text('You don’t see comments or prayer requests from these people. They aren’t told.', style: t.textTheme.bodySmall),
        const SizedBox(height: 12),
        if (people.isEmpty)
          const BethelEmptyState(icon: Icons.block_rounded, title: 'No one is blocked', message: 'You can block someone from Report on a comment or prayer request.'),
        for (final p in people)
          HairlineRow(
            leading: const RowIcon(Icons.person_outline_rounded),
            title: p.value,
            showChevron: false,
            trailing: TextButton(onPressed: () => state.unblockPerson(p.key), child: const Text('Unblock')),
          ),
      ]),
    );
  }
}
