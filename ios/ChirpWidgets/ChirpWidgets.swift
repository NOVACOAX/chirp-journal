import SwiftUI
import WidgetKit

// Chirp's widgets. The app saves three strings in the app group
// (lib/services/home_widget_sync.dart); nothing from an entry is in them.
// Nib's picture is CC BY-NC-SA 4.0, see NOTICE.md.

// MARK: - What the app saved

/// The widgets' view of one day.
struct Day: TimelineEntry {
  let date: Date
  /// Null when signed out.
  let streak: Int?
  let written: Bool
  let clipDone: Bool
}

struct Saved {
  private let clipDay, writtenDay, plan: String

  init() {
    let data = UserDefaults(suiteName: "group.com.magpiethebrand.journal")
    clipDay = data?.string(forKey: "clip_day") ?? ""
    writtenDay = data?.string(forKey: "written_day") ?? ""
    plan = data?.string(forKey: "streak_plan") ?? ""
  }

  /// The same yyyy-MM-dd the app writes, whatever calendar the phone uses.
  private static let format: DateFormatter = {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian)
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f
  }()

  func day(_ date: Date) -> Day {
    let today = Self.format.string(from: date)
    return Day(
      date: date, streak: streak(on: date),
      written: writtenDay == today, clipDone: clipDay == today)
  }

  /// "2026-12-15:8,8,0": the number for that day and the ones after it.
  private func streak(on date: Date) -> Int? {
    let parts = plan.split(separator: ":")
    guard parts.count == 2, let first = Self.format.date(from: String(parts[0])) else { return nil }
    let counts = parts[1].split(separator: ",").compactMap { Int($0) }
    guard !counts.isEmpty else { return nil }
    let calendar = Calendar(identifier: .gregorian)
    let n = calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: date)).day ?? 0
    return counts[min(max(n, 0), counts.count - 1)]
  }
}

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Day {
    Day(date: Date(), streak: 12, written: true, clipDone: true)
  }

  func getSnapshot(in context: Context, completion: @escaping (Day) -> Void) {
    let now = Saved().day(Date())
    // The widget gallery shows a full example before anything is written.
    completion(context.isPreview && (now.streak ?? 0) == 0 ? placeholder(in: context) : now)
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<Day>) -> Void) {
    let saved = Saved()
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    let midnights = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    completion(Timeline(entries: ([Date()] + midnights).map(saved.day), policy: .atEnd))
  }
}

// MARK: - Pieces

/// `homeWidget` is how the home_widget plugin knows a link is a widget's.
private func link(_ action: String) -> URL { URL(string: "chirp://action/\(action)?homeWidget")! }

private let writeLink = link("new_entry")
private let streakLink = link("open_streaks")

private func streakLabel(_ day: Day) -> String {
  guard let n = day.streak else { return "Streaks" }
  return "\(n) day streak" + (day.written ? "" : ", nothing written yet today")
}

extension View {
  @ViewBuilder fileprivate func widgetBackground(_ color: Color) -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(color, for: .widget)
    } else {
      padding().frame(maxWidth: .infinity, maxHeight: .infinity).background(color)
    }
  }
}

private struct Streak: View {
  let day: Day
  var unit = false

  var body: some View {
    if let n = day.streak {
      HStack(spacing: 4) {
        Image(systemName: day.written ? "flame.fill" : "flame").foregroundColor(.orange)
        Text(unit ? "\(n) \(n == 1 ? "day" : "days")" : "\(n)").monospacedDigit()
      }
      .font(.subheadline.weight(.semibold))
      .foregroundColor(Color("Ink"))
      .widgetAccentable()
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(streakLabel(day))
    }
  }
}

// MARK: - Medium: five buttons

private struct CaptureView: View {
  let day: Day

  var body: some View {
    VStack(spacing: 4) {
      HStack {
        Text("Chirp").font(.subheadline.weight(.semibold)).foregroundColor(Color("Ink"))
        Spacer()
        // Room around the number, so it is easy to hit.
        Link(destination: streakLink) {
          Streak(day: day).padding(.leading, 28).padding(.vertical, 8).contentShape(Rectangle())
        }
      }
      HStack(spacing: 0) {
        button("new_entry", "square.and.pencil", "Write", says: "New entry")
        button("new_photo_entry", "camera", "Photo", says: "Take a photo")
        button("new_video_entry", "video", "Video", says: "Add a video")
        button("new_voice_entry", "mic", "Voice", says: "Record a voice note")
        button(
          "todays_clip", "timer", "1 second",
          says: day.clipDone ? "Today's second, saved" : "Today's second", done: day.clipDone)
      }
    }
    .widgetBackground(Color("WidgetBackground"))
  }

  private func button(
    _ action: String, _ icon: String, _ name: String, says: String, done: Bool = false
  ) -> some View {
    Link(destination: link(action)) {
      VStack(spacing: 5) {
        ZStack(alignment: .bottomTrailing) {
          Image(systemName: icon)
            .font(.system(size: 19, weight: .medium))
            .frame(width: 46, height: 46)
            .background(Circle().fill(Color("Button")))
            .widgetAccentable()
          if done {
            Image(systemName: "checkmark.circle.fill")
              .font(.system(size: 17))
              .background(Circle().fill(Color("WidgetBackground")))
          }
        }
        Text(name).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
      }
      .foregroundColor(Color("Ink"))
      .frame(maxWidth: .infinity)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(says)
    .accessibilityAddTraits(.isButton)
  }
}

struct ChirpCapture: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "ChirpCapture", provider: Provider()) { CaptureView(day: $0) }
      .configurationDisplayName("Capture")
      .description("New entry, photo, video, voice and today's second.")
      .supportedFamilies([.systemMedium])
  }
}

// MARK: - Small: Nib

private struct SmallView: View {
  let day: Day

  var body: some View {
    VStack(spacing: 6) {
      nib.frame(maxHeight: .infinity)
      Streak(day: day, unit: true)
      Label("Write", systemImage: "square.and.pencil")
        .font(.footnote.weight(.semibold))
        .foregroundColor(Color("Ink"))
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Capsule().fill(Color("Button")))
    }
    .widgetBackground(Color("WidgetBackground"))
    .widgetURL(writeLink)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("New entry. " + streakLabel(day))
  }

  @ViewBuilder private var nib: some View {
    let image = Image("Nib").resizable()
    if #available(iOS 18.0, *) {
      image.widgetAccentedRenderingMode(.desaturated).scaledToFit()
    } else {
      image.scaledToFit()
    }
  }
}

struct ChirpSmall: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "ChirpSmall", provider: Provider()) { SmallView(day: $0) }
      .configurationDisplayName("Write with Nib")
      .description("Your streak, and a new entry in one tap.")
      .supportedFamilies([.systemSmall])
  }
}

// MARK: - Lock Screen

struct ChirpLockWrite: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "ChirpLockWrite", provider: Provider()) { _ in
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: "square.and.pencil").font(.title2)
      }
      .widgetBackground(.clear)
      .widgetURL(writeLink)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("New entry")
    }
    .configurationDisplayName("New entry")
    .description("Start writing from the Lock Screen.")
    .supportedFamilies([.accessoryCircular])
  }
}

struct ChirpLockStreak: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "ChirpLockStreak", provider: Provider()) { day in
      ZStack {
        AccessoryWidgetBackground()
        VStack(spacing: 0) {
          Image(systemName: day.written ? "flame.fill" : "flame").font(.body)
          if let n = day.streak {
            Text("\(n)").font(.headline).monospacedDigit().minimumScaleFactor(0.6)
          }
        }
      }
      .widgetBackground(.clear)
      .widgetURL(streakLink)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(streakLabel(day))
    }
    .configurationDisplayName("Streak")
    .description("How many days in a row you've written.")
    .supportedFamilies([.accessoryCircular])
  }
}

@main
struct ChirpWidgets: WidgetBundle {
  var body: some Widget {
    ChirpCapture()
    ChirpSmall()
    ChirpLockWrite()
    ChirpLockStreak()
  }
}
