import 'package:chirp_journal/services/places.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';

/// What to tell the writer after "Find places from your photos".
String backfillMessage(BackfillResult r) {
  final parts = <String>[
    if (r.checked == 0)
      'No entries with photos are missing a place.'
    else
      'Found places for ${r.found} of ${_n(r.checked, 'entry', 'entries')}.',
    if (r.found < r.checked)
      'Photos picked from the gallery often have their location removed.',
    if (r.named > 0) 'Named ${_n(r.named, 'place', 'places')}.',
  ];
  return parts.join(' ');
}

/// Runs the sweep behind a progress dialog, then shows what it found.
Future<BackfillResult> runPhotoBackfillWithUi() async {
  final done = ValueNotifier<(int, int)>((0, 0));
  // * Name lookups are a second apart, so a big journal can take minutes.
  var cancelled = false;
  Get.dialog(
    PopScope(
      canPop: false,
      child: AlertDialog(
        content: ValueListenableBuilder<(int, int)>(
          valueListenable: done,
          builder: (_, p, _) => Row(
            children: [
              const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Text(
                  p.$2 == 0
                      ? 'Looking at your photos…'
                      : 'Looking at your photos… ${p.$1} of ${p.$2}',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => cancelled = true,
            child: const Text('Cancel'),
          ),
        ],
      ),
    ),
    barrierDismissible: false,
  );
  BackfillResult result;
  try {
    result = await Places.instance.findPlacesFromPhotos(
      onProgress: (d, t) => done.value = (d, t),
      isCancelled: () => cancelled,
    );
  } finally {
    if (Get.isDialogOpen ?? false) Get.back();
    done.dispose();
  }
  await Get.dialog(
    AlertDialog(
      title: const Text('Find places from your photos'),
      content: Text(backfillMessage(result)),
      actions: [TextButton(onPressed: Get.back, child: const Text('OK'))],
    ),
  );
  return result;
}
