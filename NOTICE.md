# Notice

Copyright (C) 2024-2026 the Chirp Journal authors.

## Source code

The source code of Chirp Journal is free software: you can redistribute it
and/or modify it under the terms of the GNU General Public License as
published by the Free Software Foundation, either version 3 of the License,
or (at your option) any later version. See [LICENSE](LICENSE).

This program is distributed in the hope that it will be useful, but WITHOUT
ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS
FOR A PARTICULAR PURPOSE. See the GNU General Public License for more
details.

### Additional permission: app stores

As an additional permission under section 7 of the GNU General Public
License version 3, you may distribute this program, or a work based on it,
through an app store whose terms of service add restrictions or conditions
for the people who receive it (for example, the Apple App Store or Google
Play), as long as you make the Corresponding Source available under the GNU
General Public License, as the License requires. You may remove this
permission from your copies or modified versions.

## Nib the magpie, the mood backgrounds, the writing prompts and the welcome-screen images

These are licensed under
[Creative Commons Attribution-NonCommercial-ShareAlike 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)
(CC BY-NC-SA 4.0), not the GPL:

- Nib's artwork: everything in `mascot/` (drawings, SVGs, PNGs, animations
  and the character sheet).
- The code that draws Nib: `lib/widgets/nib/`.
- Nib's picture on the widgets: `ios/ChirpWidgets/Assets.xcassets/Nib.imageset/`
  and `android/app/src/main/res/drawable-nodpi/widget_nib.png`.
- The mood background doodles and the code that draws and lays them out:
  `lib/widgets/backgrounds/`.
- The badge art (Nib's nest, the trinkets, their metals and motion) and the
  code that draws it: `lib/widgets/badges/`.
- The writing prompts, written in Nib's voice: `lib/services/prompt_library.dart`.
- The let-go paper crumple and the code that draws it:
  `lib/widgets/rant/crumple_painter.dart`.
- Nib's let-go rhymes: `lib/services/nib_rhymes.dart`.
- The welcome-screen images `.assets/images/BG1.webp` to `BG4.webp`, made
  by the Chirp Journal authors with an AI image generator. (Some countries
  don't give AI-generated images copyright; where they have it, this
  license applies.)

You may share and adapt them if you credit "Nib the magpie by the Chirp
Journal authors" (or "Chirp Journal" for the backgrounds and images), link the license, say
what you changed, share your adaptations under the same license, and don't
use them for commercial purposes. For commercial use, ask the Chirp Journal
authors.

### Additional permission: Nib in the app

As an additional permission under section 7 of the GNU General Public
License version 3, you may combine this program with the parts above and
distribute the combination, as long as those parts stay under CC BY-NC-SA
4.0. That means a copy that includes them may not be distributed
commercially; to distribute one commercially, remove or replace them
first. The rest of the program stays under the GPL.

## On-device AI

- **llama.cpp** (`native/llama.cpp`, a git submodule) is © the ggml
  authors under the MIT License.
- **Cactus** (`native/cactus/`, the prebuilt engine) is © Cactus Compute
  under the Apache License 2.0; see `native/cactus/LICENSE`.
- The models are not part of the app. They are downloaded from Hugging Face
  only after the user opts in, and keep their own licenses:
  Qwen3-1.7B (Apache 2.0, Qwen), multilingual-e5-small (MIT, intfloat),
  Whistle and Mirage (Apache 2.0, Cactus Compute).
- Nib's voice (the chat prompt, greetings, rhymes and onboarding cards) is
  licensed like Nib, under CC BY-NC-SA 4.0.

## What the licenses do not cover

These are not licensed under the GPL or CC BY-NC-SA, which give you no
rights to them:

- **Names and logos.** "Chirp Journal", "MAgPIE" and "Nib", the app icon,
  the logos and the splash images are trademarks of their owners. A fork
  you distribute must use its own name, icon and logos, and must not use
  Nib in them or in its store listing. Nib may stay inside a fork's
  screens.
- **Photos.** `.assets/images/backgrounds/` and
  `.assets/images/erik-jan-leusink---SDX4KWIbA-unsplash.webp` are photos
  from [Unsplash](https://unsplash.com), used under the
  [Unsplash License](https://unsplash.com/license). Each file name credits
  its photographer.
- **Other trademarks.** The Google and Apple logos are trademarks of Google
  LLC and Apple Inc., used for their sign-in buttons.
- **Dependencies.** Packages from pub.dev keep their own licenses.
