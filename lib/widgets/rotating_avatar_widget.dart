import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// The `RotatingAvatar` class is a  widget that displays a rotating circle avatar with an audio
/// track icon, and the rotation can be controlled based on the `isPlaying` parameter.
class RotatingAvatar extends StatefulWidget {
  final bool isPlaying;

  const RotatingAvatar({super.key, required this.isPlaying});

  @override
  State<RotatingAvatar> createState() => _RotatingAvatarState();
}

class _RotatingAvatarState extends State<RotatingAvatar>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(seconds: 3),
      vsync: this,
    )..repeat();

    if (!widget.isPlaying) {
      _controller.stop();
    }
  }

  @override
  void didUpdateWidget(RotatingAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: CircleAvatar(
        backgroundColor: Get.theme.colorScheme.tertiaryContainer,
        radius: 25.0,
        child: Icon(
          Icons.multitrack_audio,
          color: Get.theme.colorScheme.onTertiaryContainer,
          size: 35,
        ),
      ),
    );
  }
}
