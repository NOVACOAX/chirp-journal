import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:chirp_journal/widgets/nib/nib_empty_state.dart';
import 'package:chirp_journal/services/ai/personas.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// `/people`: the pages Nib keeps about people.
class PeoplePage extends StatelessWidget {
  const PeoplePage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = PersonaStore.instance;
    return Scaffold(
      appBar: AppBar(centerTitle: false, title: const Text('People')),
      body: Obx(() {
        store.version.value;
        final people = store.all;
        if (people.isEmpty) {
          return const NibEmptyState(
            motion: NibExpression.shy,
            title: 'No people yet',
            body:
                'When you write about someone often, Nib asks whether to '
                'keep a page about them. Nothing is made without asking.',
          );
        }
        return ListView(
          children: [
            for (final p in people)
              ListTile(
                leading: CircleAvatar(
                  child: Text(p.name.isEmpty ? '?' : p.name[0].toUpperCase()),
                ),
                title: Text(p.name),
                subtitle: p.notes.trim().isEmpty
                    ? null
                    : Text(
                        p.notes,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                onTap: () => Get.toNamed(RouteClass.person, arguments: p.id),
              ),
          ],
        );
      }),
    );
  }
}
