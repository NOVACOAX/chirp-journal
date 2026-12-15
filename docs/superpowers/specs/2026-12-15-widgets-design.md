# Chirp widgets, design

Approved in chat on 2026-12-15 ("it looks right. also update the android
widget to look like this").

## Why

Start an entry in one tap, before the moment passes. The streak is the one
thing worth seeing without opening Chirp.

## What

| Widget | iPhone | Android | Tap |
|---|---|---|---|
| Row: "Chirp", streak, five labelled buttons (Write, Photo, Video, Voice, 1 second with a tick once today's clip is saved) | Home Screen, medium | the existing capture widget, restyled | each button starts that entry; the streak opens Streaks |
| Small: Nib, streak, Write | Home Screen, small | new, 2×2 | new entry |
| Round: pencil | Lock Screen | none (no Lock Screen widgets) | new entry |
| Round: flame and streak | Lock Screen | none | Streaks |

- Nothing private: no entry text, moods, names or photos.
- Right without opening Chirp: the tick goes at midnight, and the streak
  follows freezes and endings day by day.
- Not written yet today: the flame is an outline. Written: filled.
- Signed out: no streak, no tick; buttons still open Chirp.
- Chirp's colours in light and dark; on iPhone the tinted style works.

## Non-goals

Today's prompt, recent entries, typing in a widget, a Live Activity.

## Approaches

1. **The app sends a week of streak numbers** (picked): the rule stays in
   `streaks.dart` only, and a widget just looks up today.
2. Send the written days and redo the streak rule in Swift and Kotlin: three
   copies of one rule that would drift apart.
3. Send only today's number: wrong the day after a missed day.

## Constraints

- iPhone widgets read the app's data through an App Group,
  `group.com.magpiethebrand.journal`. Lock Screen widgets need iOS 16, so the
  extension's minimum is 16.0 while the app stays on 15.0.
- The user has a free Apple account: installs last 7 days, no release yet.
- Nib artwork is CC BY-NC-SA (NOTICE.md).
