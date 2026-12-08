import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  test('publishing the same, changed AppData still tells listeners', () {
    final data = AppData();
    appData.value = data;
    var heard = 0;
    final worker = ever(appData, (_) => heard++);

    // Settings change the object in place, and the box hands the same
    // object back.
    data.showDailyPrompt = false;
    publishAppData(data);

    expect(heard, 1);
    worker.dispose();
  });
}
