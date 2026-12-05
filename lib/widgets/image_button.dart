import 'package:flutter/material.dart';

/// The `ImageButton` class is a Flutter widget that displays an image with an interactive touch area
/// that triggers a function when tapped.
class ImageButton extends StatelessWidget {
  final String imageAssetLocation;
  final double width;
  final Function()? onTap;

  const ImageButton({
    super.key,
    required this.imageAssetLocation,
    required this.onTap,
    required this.width,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Image(
          image: AssetImage(imageAssetLocation),
          width: width,
          fit: BoxFit.cover,
        ),
        Positioned.fill(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              splashColor: Theme.of(context)
                  .colorScheme
                  .primaryContainer
                  .withValues(alpha: 0.2),
              onTap: onTap,
            ),
          ),
        ),
      ],
    );
  }
}
