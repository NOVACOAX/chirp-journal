import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/screens/vault/vault_flows.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/theme_settings.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class AppearanceScreen extends StatefulWidget {
  const AppearanceScreen({super.key});

  @override
  State<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends State<AppearanceScreen> {
  /// Whether the phone offers its own palette (Android 12+).
  late final Future<bool> _hasSystemColors = DynamicColorPlugin.getCorePalette()
      .then((palette) => palette != null)
      .catchError((_) => false);

  /// Seed colors offered for the custom theme, one every 30° of hue.
  static final List<Color> _swatches = [
    for (var hue = 0; hue < 360; hue += 30)
      HSVColor.fromAHSV(1, hue.toDouble(), 0.65, 0.75).toColor(),
  ];

  Future<void> _save(void Function(AppData data) change) async {
    final data = appData.value;
    change(data);
    await AppDataController().updateTheme(newData: data);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        elevation: 2,
        title: const Text('Appearance'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: Obx(() {
        final settings = themeSettings.value;
        return ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            _header('Theme'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_outlined),
                    label: Text('System'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_outlined),
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_outlined),
                    label: Text('Dark'),
                  ),
                ],
                selected: {settings.mode},
                onSelectionChanged: (selection) =>
                    _save((data) => data.themeMode = selection.first.name),
              ),
            ),
            const SizedBox(height: 16),
            _header('Colors'),
            FutureBuilder<bool>(
              future: _hasSystemColors,
              builder: (context, snapshot) {
                final available = snapshot.data ?? false;
                return SwitchListTile(
                  secondary: const Icon(Icons.wallpaper_outlined),
                  title: const Text("Use your phone's colors"),
                  subtitle: Text(
                    available
                        ? 'Match the colors of your wallpaper.'
                        : 'Needs Android 12 or later.',
                  ),
                  value: available && settings.followSystemColors,
                  onChanged: available
                      ? (value) =>
                            _save((data) => data.followSystemColors = value)
                      : null,
                );
              },
            ),
            FutureBuilder<bool>(
              future: _hasSystemColors,
              builder: (context, snapshot) {
                final usingSystem =
                    (snapshot.data ?? false) && settings.followSystemColors;
                return AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: usingSystem ? 0.4 : 1,
                  child: IgnorePointer(
                    ignoring: usingSystem,
                    child: _colorChoices(settings),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            _header('Journal'),
            SwitchListTile(
              secondary: const Icon(Icons.add_reaction_outlined),
              title: const Text('Ask for a mood on new entries'),
              value: appData.value.askMoodOnNewEntry,
              onChanged: (value) =>
                  _save((data) => data.askMoodOnNewEntry = value),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.texture),
              title: const Text('Mood backgrounds'),
              subtitle: const Text(
                'Doodles behind each entry, coloured by its mood',
              ),
              value: appData.value.moodBackgrounds,
              onChanged: (value) =>
                  _save((data) => data.moodBackgrounds = value),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.lightbulb_outline),
              title: const Text('Daily prompt'),
              subtitle: const Text(
                'A prompt to write about at the top of Home',
              ),
              value: appData.value.showDailyPrompt,
              onChanged: (value) =>
                  _save((data) => data.showDailyPrompt = value),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.local_fire_department_outlined),
              title: const Text('Always put rants in the vault'),
              subtitle: const Text('Kept rants go straight to the vault'),
              value: appData.value.alwaysPrivateRants,
              onChanged: (value) async {
                // * Needs a vault: set one up first.
                if (value && !await ensureVaultSetUp()) return;
                await _save((data) => data.alwaysPrivateRants = value);
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.emoji_food_beverage_outlined),
              title: const Text('Always put tea in the vault'),
              subtitle: const Text("Don't ask when you close new tea"),
              value: appData.value.alwaysPrivateTea,
              onChanged: (value) async {
                if (value && !await ensureVaultSetUp()) return;
                await _save((data) => data.alwaysPrivateTea = value);
              },
            ),
          ],
        );
      }),
    );
  }

  Widget _header(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Text(
      text,
      style: Get.theme.textTheme.titleSmall?.copyWith(
        color: Get.theme.colorScheme.primary,
      ),
    ),
  );

  Widget _colorChoices(ThemeSettings settings) {
    final isCustom = settings.colorScheme == customColorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final scheme in ColorSchemes.values)
                ChoiceChip(
                  avatar: CircleAvatar(
                    backgroundColor: AppFunctions().getColor(scheme),
                  ),
                  label: Text(scheme.name.capitalizeFirst!),
                  selected: settings.colorScheme == scheme.toString(),
                  onSelected: (_) =>
                      _save((data) => data.colorScheme = scheme.toString()),
                ),
              ChoiceChip(
                avatar: const Icon(Icons.palette_outlined),
                label: const Text('Custom'),
                selected: isCustom,
                onSelected: (_) => _save((data) {
                  data.colorScheme = customColorScheme;
                  data.customSeedColor ??= _swatches.first.toARGB32();
                }),
              ),
            ],
          ),
        ),
        if (isCustom) ...[
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final color in _swatches)
                  _Swatch(
                    color: color,
                    selected: settings.customSeed == color.toARGB32(),
                    onTap: () => _save(
                      (data) => data.customSeedColor = color.toARGB32(),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _HueSlider(
            seed: Color(settings.customSeed ?? _swatches.first.toARGB32()),
            onChangeEnd: (color) =>
                _save((data) => data.customSeedColor = color.toARGB32()),
          ),
        ],
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Color',
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: CircleAvatar(
          radius: 20,
          backgroundColor: color,
          child: selected
              ? Icon(
                  Icons.check,
                  color:
                      ThemeData.estimateBrightnessForColor(color) ==
                          Brightness.dark
                      ? Colors.white
                      : Colors.black,
                )
              : null,
        ),
      ),
    );
  }
}

/// Fine-tunes the custom color's hue. Applies the theme when the user lets
/// go, so the whole app doesn't rebuild on every drag frame.
class _HueSlider extends StatefulWidget {
  const _HueSlider({required this.seed, required this.onChangeEnd});

  final Color seed;
  final ValueChanged<Color> onChangeEnd;

  @override
  State<_HueSlider> createState() => _HueSliderState();
}

class _HueSliderState extends State<_HueSlider> {
  late double _hue = HSVColor.fromColor(widget.seed).hue;

  @override
  void didUpdateWidget(covariant _HueSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seed != widget.seed) {
      _hue = HSVColor.fromColor(widget.seed).hue;
    }
  }

  Color get _color => HSVColor.fromAHSV(1, _hue, 0.65, 0.75).toColor();

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: CircleAvatar(radius: 14, backgroundColor: _color),
      title: Slider(
        value: _hue,
        max: 359,
        label: 'Hue',
        onChanged: (value) => setState(() => _hue = value),
        onChangeEnd: (_) => widget.onChangeEnd(_color),
      ),
    );
  }
}
