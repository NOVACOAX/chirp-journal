import 'package:flutter/material.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:animated_switcher_transitions/animated_switcher_transitions.dart';

class FavoriteIconButton extends StatefulWidget {
  final ValueNotifier<JournalModel?> entry;

  const FavoriteIconButton({super.key, required this.entry});

  @override
  State<FavoriteIconButton> createState() => _FavoriteIconButtonState();
}

class _FavoriteIconButtonState extends State<FavoriteIconButton> {
  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () {
        setState(() {
          widget.entry.value!.favorite = !widget.entry.value!.favorite;
        });
        JournalEntriesController.instance.saveEntriesToLocalStorage(
          widget.entry.value,
        );
      },
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        transitionBuilder: widget.entry.value!.favorite
            ? AnimatedSwitcherTransitions.zoomOut
            : AnimatedSwitcherTransitions.zoomIn,
        child: widget.entry.value!.favorite
            ? ShaderMask(
                key: ValueKey<bool>(widget.entry.value!.favorite),
                shaderCallback: (Rect bounds) {
                  return const LinearGradient(
                    colors: [
                      Color.fromARGB(255, 164, 24, 14),
                      Color.fromARGB(255, 231, 5, 5),
                      Color.fromARGB(255, 135, 18, 12),
                      Color.fromARGB(255, 70, 9, 4),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ).createShader(bounds);
                },
                child: const Icon(
                  Icons.favorite,
                  color: Colors.white,
                  size: 24,
                ),
              )
            : Icon(
                Icons.favorite_outline,
                key: ValueKey<bool>(widget.entry.value!.favorite),
                size: 24,
              ),
      ),
    );
  }
}
