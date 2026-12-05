"""Builds mascot/character-sheet.html and the example social images from build.py's parts."""
import html


def build(b):
    C = b.C
    pose = {s: (t, u, fn) for s, t, u, fn in b.POSES}

    def P(slug, sticker=False, vb=None):
        art = b._no_shadow(pose[slug][2]) if sticker else pose[slug][2]()
        return b.svg_doc(art, vb or b.POSE_VB, sticker=sticker)

    faces = "".join(
        f'<figure class="card"><div class="stage">{b.svg_doc(fn(), b.HEAD_VB)}</div>'
        f'<figcaption><b>{t}</b><span>{u}</span></figcaption></figure>'
        for s, t, u, fn in b.EXPRESSIONS)
    poses = "".join(
        f'<figure class="card"><div class="stage">{b.svg_doc(fn(), b.POSE_VB)}</div>'
        f'<figcaption><b>{t}</b><span>{u}</span><code>nib-{s}</code></figcaption></figure>'
        for s, t, u, fn in b.POSES)

    # anatomy callouts: (n, feature point, marker point, label, note)
    callouts = [
        (1, (262, 84), (150, 60), "Nib crest", "Shaped like a fountain-pen nib, slit and all. Never remove it — it’s the name."),
        (2, (190, 150), (70, 140), "Head sheen", "One teal highlight on the crown. Magpie iridescence, simplified."),
        (3, (146, 286), (52, 290), "Shoulder patches", "White scapulars on both wings — the magpie’s tell."),
        (4, (130, 372), (52, 376), "Teal wingtips", "Iridescent primaries; also the tips of the wing-hands."),
        (5, (300, 200), (440, 140), "Big glossy eyes", "Always at least one white catchlight. Eyes carry the emotion."),
        (6, (344, 250), (448, 228), "Rosy cheeks", "Borrowed from the app icon’s bird."),
        (7, (266, 258), (448, 300), "Cream beak", "Small and soft-pointed. Opens for speech, never a grin."),
        (8, (334, 360), (448, 372), "White belly", "Clean paper white, like a fresh page."),
    ]
    marks = "".join(
        f'<path d="M{fx} {fy} L{mx} {my}" stroke="{C["rose"]}" stroke-width="3" stroke-dasharray="2 6" stroke-linecap="round"/>'
        f'<circle cx="{fx}" cy="{fy}" r="6" fill="{C["rose"]}"/>'
        f'<circle cx="{mx}" cy="{my}" r="17" fill="{C["rose"]}" stroke="{C["paper"]}" stroke-width="4"/>'
        f'<text x="{mx}" y="{my+7}" text-anchor="middle" font-size="20" font-weight="700" fill="{C["paper"]}" '
        f'font-family="Poppins, system-ui, sans-serif">{n}</text>'
        for n, (fx, fy), (mx, my), _, _ in callouts)
    anatomy_svg = b.svg_doc(b.bird(look=(0, 0.05)) + marks, "0 30 512 470")
    anatomy_list = "".join(f'<li><i>{n}</i><div><b>{t}</b><span>{d}</span></div></li>' for n, _, _, t, d in callouts)

    swatches = [
        ("Ink", C["ink"], "Outlines, text"), ("Plumage", C["plume"], "Head, wings, tail"),
        ("Sheen", C["sheen"], "Wingtips, crown"), ("Paper", C["paper"], "Belly, eyes"),
        ("Cream", C["cream"], "Beak, pages"), ("Olive", C["olive"], "Journal, brand fields"),
        ("Cheek", C["cheek"], "Blush"), ("Shiny gold", C["gold"], "Treasures, sparkles"),
        ("Rose", C["rose"], "Hearts, ribbon"),
    ]
    sw = "".join(f'<li><span style="background:{h}"></span><b>{n}</b><code>{h}</code><em>{u}</em></li>' for n, h, u in swatches)

    traits = [("Curious", 5), ("Warm", 5), ("Cheeky", 3), ("Sentimental", 4), ("Pushy", 1)]
    meters = "".join(
        f'<li><span>{t}</span><div class="meter" role="img" aria-label="{t}: {v} of 5">'
        + "".join(f'<i class="{"on" if k < v else ""}"></i>' for k in range(5)) + '</div></li>'
        for t, v in traits)

    lines = [
        ("Daily reminder", "Found any shinies today? Even a small one counts."),
        ("Entry saved", "Tucked away safe. That one’s a keeper."),
        ("7-day streak", "Seven days of shinies. My nest is getting full."),
        ("Missed a day", "Shinies don’t expire. Want to tell me about today?"),
        ("Empty journal", "Nothing here yet. What’s one thing you noticed today?"),
        ("On this day", "Look what I found from a year ago…"),
        ("Backup done", "Flew a copy to your Drive. Your pages are safe."),
        ("Sync failed", "Oops, I dropped something. Let’s try that again."),
        ("App locked", "Your secrets stay secret. I don’t peek."),
    ]
    voice_rows = "".join(f"<tr><td>{m}</td><td>“{html.escape(t)}”</td></tr>" for m, t in lines)

    face = {s: fn for s, _, _, fn in b.EXPRESSIONS}

    def F(slug, sticker=False):
        return b.svg_doc(face[slug](), b.HEAD_VB, sticker=sticker)

    thumb = (f'<div class="yt"><div class="yt-art">{P("pointing", True)}</div>'
             f'<div class="yt-copy"><b>Journal in</b><b class="big">5 min</b><b>a day</b></div>'
             f'<span class="yt-time">8:42</span></div>')
    insta = (f'<div class="ig"><div class="ig-copy"><small>Today’s prompt</small>'
             f'<p>One for sorrow, two for joy.</p><span>Write one hard thing. Then find two good ones.</span></div>'
             f'<div class="ig-art">{P("writing", True)}</div></div>')
    phone = (f'<div class="phone"><div class="ph-bar"><span>9:41</span><span>●●●</span></div>'
             f'<div class="ph-head">Home</div><div class="ph-body"><div class="ph-art">{P("peek")}</div>'
             f'<b>Nothing here yet</b><span>What’s one thing you noticed today?</span>'
             f'<em>Write first entry</em></div>'
             f'<div class="ph-nav"><i class="on"></i><i></i><i></i></div></div>')
    notif = (f'<div class="notif-wrap"><div class="notif"><div class="av">{F("happy")}</div>'
             f'<div><small>Chirp Journal · now</small><b>Found any shinies today?</b>'
             f'<span>Even a small one counts. Tap to write.</span></div></div>'
             f'<div class="notif"><div class="av">{F("starstruck")}</div>'
             f'<div><small>Chirp Journal · 8:00</small><b>Look what I found from a year ago…</b>'
             f'<span>“First coffee in the new flat. Rain all day.”</span></div></div></div>')
    lock = (f'<div class="lock"><div class="lock-art">{F("shy", True)}</div>'
            f'<b>Your secrets stay secret.</b><span>I don’t peek.</span><em>Unlock with fingerprint</em></div>')

    anims = [
        ("idle", "Idle", "Neutral: breathes, blinks, glances around", "The resting state", True),
        ("hello", "Hello", "Waves once, then idles", "Onboarding, welcome back", False),
        ("writing", "Writing", "Writes line after line", "Editor tips, write reminders", True),
        ("saved", "Saved", "Hops with the journal", "Entry saved", False),
        ("shiny", "Shiny", "Spins a gold shiny", "On this day, highlights", True),
        ("celebrate", "Celebrate", "Jumps, confetti burst", "Streaks, milestones", False),
        ("thinking", "Thinking", "Taps chin, bubbles pulse", "Loading, prompts", True),
        ("flying", "Flying", "Flaps with speed lines", "Backup & sync in progress", True),
        ("love", "Love", "Hugs a beating heart", "Favourites, thank-yous", True),
        ("sleeping", "Sleeping", "Zs drift up", "Night mode, quiet hours", True),
        ("oops", "Oops", "Shrugs, sweat drop", "Errors, offline", True),
        ("peek", "Peek", "Pops up, looks around", "Empty states", True),
    ]
    anim_cards = "".join(
        f'<figure class="card"><div class="stage anim"><img src="animations/nib-{s}.gif" alt="Nib {t.lower()} animation" '
        f'width="240" height="240" loading="lazy"></div><figcaption><b>{t}</b><span>{w}. {u}.</span>'
        f'<code>NibAnimation.{s}{"" if loop else " · plays once"}</code></figcaption></figure>'
        for s, t, w, u, loop in anims)

    face_anims = [
        ("happy", "Happy", "Bops on the beat, squint-smiles"), ("joyful", "Joyful", "Giggles, chirps, flaps"),
        ("curious", "Curious", "Tilts in, question mark bobs"), ("surprised", "Surprised", "Jolts, wings out"),
        ("starstruck", "Starstruck", "Star eyes, fluttering"), ("love", "In love", "Hugs itself, hearts float"),
        ("wink", "Wink", "Wink with a wing flourish"), ("proud", "Proud", "Chin up, wings on hips"),
        ("shy", "Shy", "Sneaks a glance, wings tucked"), ("sleepy", "Sleepy", "Nods off, jerks awake"),
        ("sad", "Sad", "Tail droops, a tear rolls"), ("determined", "Determined", "Two firm nods"),
    ]
    face_cards = "".join(
        f'<figure class="card"><div class="stage anim"><img src="animations/nib-face-{s}.gif" alt="Nib {t.lower()} expression animation" '
        f'width="240" height="240" loading="lazy"></div><figcaption><b>{t}</b><span>{w}.</span>'
        f'<code>NibExpression.{s}</code></figcaption></figure>'
        for s, t, w in face_anims)

    tree = """mascot/
├── README.md                 character bible (name, story, voice, rules)
├── character-sheet.html      this page — open in any browser
├── character-sheet.png       the whole sheet as one image
├── svg/
│   ├── poses/                nib-{pose}.svg  + nib-{pose}-sticker.svg
│   └── expressions/          nib-face-{mood}.svg + …-sticker.svg
├── png/                      1024×1024 transparent PNGs, same names
│   ├── poses/
│   └── expressions/
├── animations/               nib-{animation}.gif, nib-face-{expression}.gif, nib-transition-demo.gif
├── examples/                 youtube-thumbnail.png, instagram-post.png
└── src/
    ├── build.py              the parts + every pose (edit here)
    ├── sheet.py              this sheet + examples
    └── export_gifs.py        animation previews from the Flutter widget

lib/widgets/nib/nib_mascot.dart   NibMascot — the animated widget used in the app"""

    page = TEMPLATE
    for k, v in {
        "HERO": P("hello", True), "ANATOMY_SVG": anatomy_svg, "ANATOMY_LIST": anatomy_list,
        "SWATCHES": sw, "METERS": meters, "FACES": faces, "POSES": poses, "VOICE": voice_rows,
        "ANIMS": anim_cards, "FACE_ANIMS": face_cards, "THUMB": thumb, "INSTA": insta, "PHONE": phone, "NOTIF": notif, "LOCK": lock,
        "DO_FACE": F("proud"), "DONT_FACE": F("sad"), "TREE": html.escape(tree),
        "STORY_ART": P("shiny"), "SIZE_FACE": F("happy"), "SIZE_POSE": P("hello"),
    }.items():
        page = page.replace("{{" + k + "}}", v)
    (b.ROOT / "character-sheet.html").write_text(page)

    # standalone examples (rendered to PNG by build.py --png)
    css = TEMPLATE.split("<style>")[1].split("</style>")[0]
    ex = b.ROOT / "examples"
    ex.mkdir(exist_ok=True)
    for name, body, w, h in (("youtube-thumbnail", thumb, 1280, 720), ("instagram-post", insta, 1080, 1080)):
        (ex / f"{name}.html").write_text(
            f'<!DOCTYPE html><html data-theme="light"><head><meta charset="utf-8">{FONTS}<style>{css}'
            f'body{{margin:0;background:transparent}}.yt,.ig{{width:{w}px;border-radius:0}}</style></head>'
            f'<body>{body}</body></html>')


FONTS = ('<link rel="preconnect" href="https://fonts.googleapis.com">'
         '<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>'
         '<link href="https://fonts.googleapis.com/css2?family=Poppins:wght@400;500;600;700;800&display=swap" rel="stylesheet">')

TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Nib Character Sheet</title>
""" + FONTS + """
<style>
/* VOICE everyday, warm: a studio model sheet for a friendly brand character
   IDEA an animation model sheet pinned to the corkboard, with stages, callouts and turnarounds
   PICTURE Nib, large, on the brand olive, then every pose and face on paper stages
   COLOUR Chirp's own: olive field, paper and cream, ink; rose and gold only as accents
   TYPE Poppins (the app's own face) heavy for display, regular for text
   LAYOUT hero art left / facts right; sections as full-width bands; grids of stages; phone stacks art, name, facts */
:root{color-scheme:light dark;
--bg:light-dark(#FDFCFB,#17190D);--ink:light-dark(#1E2010,#F1ECE1);--muted:light-dark(#5C5E4A,#B8B4A2);
--band:light-dark(#F4EEE3,#202312);--line:light-dark(#E3DACA,#353822);--hero:light-dark(#434B24,#2A3014);
--stage:#F6F1E7;--stage-ink:#1E2010;--rose:#D9645F;--gold:#D9A441;--olive:#434B24;--sheen:#4A7268;--cream:#ECE2D2}
:root[data-theme=light]{color-scheme:light}:root[data-theme=dark]{color-scheme:dark}
*{box-sizing:border-box;min-width:0}
html{scroll-padding-top:72px}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.6 Poppins,system-ui,sans-serif;overflow-x:clip}
h1,h2,h3{line-height:1.05;letter-spacing:-.02em;text-wrap:balance;margin:0}
h2{font-size:clamp(28px,4vw,42px);font-weight:800}
h3{font-size:19px;font-weight:700;letter-spacing:-.01em}
p{margin:0 0 1em;max-width:66ch}
code{font:13px/1.4 ui-monospace,Menlo,monospace;overflow-wrap:anywhere}
svg{display:block;width:100%;height:auto}
.band{padding-block:clamp(36px,5vw,72px);padding-inline:max(5vw,16px)}
.wrap{max-width:1240px;margin:0 auto}
.alt{background:var(--band)}
.lead{color:var(--muted);margin-top:10px;font-size:17px}
.sec-head{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:end;gap:8px 32px;margin-bottom:28px}
.sec-head .lead{margin:0;max-width:52ch}

/* hero */
.hero{background:var(--hero);color:#FDFCFB}
.hero .wrap{display:grid;grid-template-columns:minmax(0,1.05fr) minmax(0,1fr);gap:clamp(16px,4vw,56px);align-items:center}
.hero-art{max-width:560px;width:100%;justify-self:center}
.hero-art svg{filter:drop-shadow(0 18px 0 rgba(0,0,0,.14))}
.hero h1{font-size:clamp(84px,13vw,168px);font-weight:800;letter-spacing:-.05em;line-height:.9}
.hero .tag{font-size:clamp(19px,2.2vw,24px);font-weight:500;margin:14px 0 26px;max-width:22ch;line-height:1.3;color:#F1ECE1}
.facts{display:grid;grid-template-columns:max-content minmax(0,1fr);gap:9px 22px;margin:0;font-size:15px}
.facts dt{color:#C8CBA8}
.facts dd{margin:0;font-weight:500}
.say{display:inline-block;margin-top:26px;background:#FDFCFB;color:#1E2010;font-weight:600;padding:12px 20px;border-radius:22px 22px 22px 6px;font-size:17px}

nav.toc{position:sticky;top:0;z-index:5;background:color-mix(in srgb,var(--bg) 92%,transparent);backdrop-filter:blur(8px);border-bottom:1px solid var(--line)}
nav.toc .scroll{display:flex;gap:4px;max-width:1240px;margin:0 auto;padding:8px max(5vw,16px);overflow-x:auto;scrollbar-width:none}
nav.toc a{flex:none;color:var(--ink);text-decoration:none;font-size:14px;font-weight:500;padding:8px 14px;border-radius:999px}
nav.toc a:hover,nav.toc a:focus-visible{background:var(--band);outline:none}
@media(max-width:899px){nav.toc{position:static}}

/* anatomy */
.anat{display:grid;grid-template-columns:minmax(0,1.1fr) minmax(0,1fr);gap:clamp(20px,4vw,56px);align-items:start}
.anat-art{background:var(--stage);border-radius:28px;padding:12px}
.callouts{list-style:none;margin:0;padding:0;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:16px 22px}
.callouts li{display:flex;gap:12px;align-items:flex-start}
.callouts i{flex:none;width:28px;height:28px;border-radius:50%;background:var(--rose);color:#fff;font:700 14px/28px Poppins,sans-serif;text-align:center;font-style:normal}
.callouts b{display:block;font-size:15px}
.callouts span{display:block;color:var(--muted);font-size:14px;line-height:1.45}
.rules-mini{margin-top:26px;padding-top:22px;border-top:1px solid var(--line);display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:14px;font-size:14px}
.rules-mini b{display:block;font-size:22px;font-weight:800;letter-spacing:-.02em}
.rules-mini span{color:var(--muted)}
.swatches{list-style:none;margin:32px 0 0;padding:0;display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,150px),1fr));gap:12px}
.swatches li{display:grid;grid-template-columns:44px minmax(0,1fr);column-gap:12px;align-items:center;font-size:14px;line-height:1.35}
.swatches li span{grid-row:span 3;width:44px;height:44px;border-radius:14px;border:2px solid var(--line)}
.swatches code{color:var(--muted)}
.swatches em{font-style:normal;color:var(--muted);font-size:13px}

/* story */
.story{display:grid;grid-template-columns:minmax(0,1.35fr) minmax(0,1fr);gap:clamp(24px,5vw,72px)}
.story p{font-size:17px}
.story .first{font-size:20px;font-weight:500;line-height:1.5}
.side{display:grid;gap:26px;align-content:start}
.side-art{background:var(--stage);border-radius:28px;padding:8px 24px;max-width:360px}
.traits{list-style:none;margin:12px 0 0;padding:0;display:grid;gap:10px}
.traits li{display:grid;grid-template-columns:7.5em minmax(0,1fr);align-items:center;font-size:15px}
.meter{display:flex;gap:6px}
.meter i{width:22px;height:12px;border-radius:6px;background:var(--line)}
.meter i.on{background:var(--olive)}
:root[data-theme=dark] .meter i.on{background:#A9B46A}
@media(prefers-color-scheme:dark){:root:not([data-theme=light]) .meter i.on{background:#A9B46A}}
.ld{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:18px;font-size:15px}
.ld ul{margin:8px 0 0;padding-left:18px;color:var(--muted)}
.ld li{margin-bottom:4px}

/* grids of stages */
.grid{display:grid;gap:18px;grid-template-columns:repeat(6,minmax(0,1fr))}
.grid.poses{grid-template-columns:repeat(4,minmax(0,1fr))}
.stage.anim{padding:0;overflow:hidden;aspect-ratio:1}
.stage.anim img{display:block;width:100%;height:100%}
pre.usage{margin-top:28px}
h3.sub{font-size:22px;margin:8px 0 16px}
.trans{display:grid;grid-template-columns:minmax(0,240px) minmax(0,1fr);gap:28px;align-items:start}
.trans .lead{margin:0 0 14px}
@media(max-width:700px){.trans{grid-template-columns:minmax(0,1fr)}.trans .stage{max-width:300px}}
.grid+h3.sub{margin-top:40px}
.sub-lead{margin:-6px 0 18px;max-width:70ch}
.card{margin:0}
.stage{background:var(--stage);border-radius:22px;padding:6%}
.card figcaption{padding:10px 4px 0;font-size:14px;line-height:1.4}
.card figcaption b{display:block;font-size:15px}
.card figcaption span{color:var(--muted);display:block}
.card figcaption code{color:var(--muted);display:block;margin-top:4px;font-size:12px}

/* voice */
.voice{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1.5fr);gap:clamp(24px,5vw,64px);align-items:start}
.isnt{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:18px;font-size:15px}
.isnt ul{margin:8px 0 0;padding-left:18px;color:var(--muted)}
table{width:100%;border-collapse:collapse;font-size:15px}
th{text-align:left;font-size:13px;color:var(--muted);font-weight:500;padding:0 12px 8px 0;border-bottom:1px solid var(--line)}
td{padding:12px 12px 12px 0;border-bottom:1px solid var(--line);vertical-align:top}
td:first-child{white-space:nowrap;color:var(--muted);width:9.5em}
td:last-child{font-weight:500}

/* in-use mockups */
.uses{display:grid;grid-template-columns:minmax(0,1.6fr) minmax(0,1fr);gap:22px}
.use-cap{font-size:14px;color:var(--muted);margin-top:10px}
.use-cap b{color:var(--ink)}
.yt{container-type:inline-size;position:relative;aspect-ratio:16/9;background:#434B24;border-radius:18px;overflow:hidden;display:grid;grid-template-columns:44% 56%;align-items:center}
.yt::before{content:"";position:absolute;right:-12%;top:-30%;width:70%;aspect-ratio:1;border-radius:50%;background:#ECE2D2;opacity:.12}
.yt-art{transform:scaleX(-1);padding:2% 0 0 4%}
.yt-copy{position:relative;color:#FDFCFB;font-weight:800;line-height:.92;letter-spacing:-.04em;padding-right:6%}
.yt-copy b{display:block;font-size:8.6cqw}
.yt-copy .big{font-size:17cqw;color:#F2C25C}
.yt-time{position:absolute;right:2.2%;bottom:3.5%;background:rgba(0,0,0,.8);color:#fff;font:600 2.4cqw/1 Poppins,sans-serif;padding:.6cqw 1cqw;border-radius:.8cqw}
.ig{container-type:inline-size;aspect-ratio:1;background:#ECE2D2;border-radius:18px;overflow:hidden;position:relative;color:#1E2010}
.ig-copy{position:absolute;left:8%;top:8%;right:8%}
.ig-copy small{display:inline-block;font:600 3.6cqw/1 Poppins,sans-serif;background:#434B24;color:#FDFCFB;padding:2cqw 3.4cqw;border-radius:99px}
.ig-copy p{font-size:10.5cqw;font-weight:800;line-height:1;letter-spacing:-.04em;margin:5cqw 0 3cqw;max-width:10ch}
.ig-copy span{display:block;font-size:4.4cqw;line-height:1.35;max-width:21ch;color:#434B24;font-weight:500}
.ig-art{position:absolute;width:52%;right:-3%;bottom:-2%}
.phone{width:min(100%,300px);margin:0 auto;aspect-ratio:9/18.5;border:10px solid #1E2010;border-radius:42px;background:#FDFCFB;color:#1E2010;display:flex;flex-direction:column;overflow:hidden;font-size:13px}
.ph-bar{display:flex;justify-content:space-between;padding:10px 20px 0;font-weight:600;font-size:12px}
.ph-head{font-weight:700;font-size:22px;padding:10px 20px}
.ph-body{flex:1;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;padding:0 22px;gap:6px}
.ph-art{width:78%}
.ph-body b{font-size:17px}
.ph-body span{color:#5C5E4A;line-height:1.4}
.ph-body em{font-style:normal;margin-top:12px;background:#434B24;color:#fff;font-weight:600;padding:11px 20px;border-radius:99px}
.ph-nav{display:flex;justify-content:space-around;padding:12px 30px 18px;border-top:1px solid #E3DACA}
.ph-nav i{width:22px;height:22px;border-radius:7px;background:#E3DACA}
.ph-nav i.on{background:#434B24}
.notif-wrap{display:grid;gap:10px;background:linear-gradient(160deg,#7C8A5A,#434B24);border-radius:18px;padding:22px 16px}
.notif{display:grid;grid-template-columns:48px minmax(0,1fr);gap:12px;align-items:center;background:rgba(253,252,251,.92);color:#1E2010;border-radius:18px;padding:12px 14px;font-size:14px;line-height:1.35}
.notif small{color:#5C5E4A;font-size:12px}
.notif b{display:block}
.notif span{color:#5C5E4A}
.av{width:48px;height:48px;border-radius:14px;background:#ECE2D2;overflow:hidden}
.lock{margin-top:22px;background:#1E2010;color:#F1ECE1;border-radius:18px;padding:28px 20px;display:grid;justify-items:center;text-align:center;gap:4px}
.lock-art{width:132px;margin-bottom:8px}
.lock b{font-size:19px}
.lock span{color:#B8B4A2}
.lock em{font-style:normal;margin-top:14px;border:1.5px solid #5C5E4A;padding:10px 18px;border-radius:99px;font-size:14px;font-weight:500}
.uses-r{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:22px;align-items:start;margin-top:22px}

/* rules */
.dodont{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:22px}
.rule{border-radius:24px;padding:24px;display:grid;grid-template-columns:88px minmax(0,1fr);gap:18px;align-items:start;background:var(--band)}
.rule .face{background:var(--stage);border-radius:20px}
.rule ul{margin:8px 0 0;padding-left:18px}
.rule li{margin-bottom:6px}
.sizes{display:flex;flex-wrap:wrap;align-items:end;gap:26px;margin-top:26px}
.sizes figure{margin:0;text-align:center;font-size:13px;color:var(--muted)}
.sizes .s{background:var(--stage);border-radius:12px;padding:6px;margin:0 auto 6px}
pre{background:var(--band);border-radius:18px;padding:20px;font:13px/1.6 ui-monospace,Menlo,monospace;overflow-x:auto;margin:0}
footer{padding:28px max(5vw,16px);color:var(--muted);font-size:14px;border-top:1px solid var(--line)}

@media(max-width:1000px){.grid{grid-template-columns:repeat(4,minmax(0,1fr))}.grid.poses{grid-template-columns:repeat(3,minmax(0,1fr))}.uses{grid-template-columns:minmax(0,1fr)}}
@media(max-width:820px){.anat,.story,.voice,.dodont{grid-template-columns:minmax(0,1fr)}}
@media(max-width:700px){.hero .wrap{grid-template-columns:minmax(0,1fr)}.hero-art{max-width:340px}.grid{grid-template-columns:repeat(3,minmax(0,1fr))}.grid.poses{grid-template-columns:repeat(2,minmax(0,1fr))}.uses-r{grid-template-columns:minmax(0,1fr)}}
@media(max-width:600px){.callouts,.ld,.isnt{grid-template-columns:minmax(0,1fr)}.rule{grid-template-columns:64px minmax(0,1fr);padding:18px}.rules-mini{grid-template-columns:minmax(0,1fr)}
td:first-child{white-space:normal;width:7em}}
@media(prefers-reduced-motion:no-preference){.hero-art svg{animation:bob 4s ease-in-out infinite}@keyframes bob{50%{transform:translateY(-8px)}}}
</style>
</head>
<body>

<header class="hero band">
  <div class="wrap">
    <div class="hero-art">{{HERO}}</div>
    <div>
      <h1>Nib</h1>
      <p class="tag">The magpie who collects small, shiny moments. Mascot of Chirp Journal.</p>
      <dl class="facts">
        <dt>Species</dt><dd>Eurasian magpie (<i>Pica pica</i>)</dd>
        <dt>Pronouns</dt><dd>they / them</dd>
        <dt>Home</dt><dd>A hedge behind a stationery shop</dd>
        <dt>Job</dt><dd>Keeper of shinies, daily chirper</dd>
        <dt>Signature</dt><dd>A crest shaped like a pen nib</dd>
        <dt>Carries</dt><dd>A matchbook-sized olive journal</dd>
      </dl>
      <span class="say">“Found any shinies today?”</span>
    </div>
  </div>
</header>

<nav class="toc" aria-label="Sections"><div class="scroll">
  <a href="#story">Story</a><a href="#anatomy">Anatomy</a><a href="#expressions">Expressions</a><a href="#poses">Poses</a><a href="#animations">Animations</a>
  <a href="#voice">Voice</a><a href="#in-use">In use</a><a href="#rules">Rules</a><a href="#files">Files</a>
</div></nav>

<section class="band" id="story"><div class="wrap story">
  <div>
    <h2>A collector who changed what they collect</h2>
    <p class="lead">Backstory, in the order you’d tell it in an onboarding screen or an About page.</p>
    <p class="first">Nib grew up in the hedge behind a little stationery shop, and like every magpie, they collected shiny things: bottle caps, foil, one very lost earring.</p>
    <p>One autumn the nest got so full it tipped right over. Sorting through the pile, Nib noticed something. None of the bottle caps reminded them of anything. The things they actually missed were moments: rain drumming on the shop’s awning, a kid laughing at a pigeon, the first warm morning of spring.</p>
    <p>You can’t carry a moment in your beak. So Nib fished a broken fountain-pen nib out of the shop’s bin, tucked a scrap of paper into a matchbook, and started writing moments down instead. The nib became their name (and, somehow, the shape of their crest).</p>
    <p>Now Nib collects <b>small shinies</b>: tiny, everyday moments worth keeping. Once a day they chirp to ask if you found any. They never read your journal. A magpie knows the difference between collecting and taking.</p>
    <p><b>One for sorrow, two for joy.</b> Nib knows the old magpie rhyme and lives by it. Write down one hard thing if you need to, then go looking for two good ones.</p>
  </div>
  <div class="side">
    <div class="side-art">{{STORY_ART}}</div>
    <div>
      <h3>Personality</h3>
      <ul class="traits">{{METERS}}</ul>
    </div>
    <div class="ld">
      <div><h3>Loves</h3><ul><li>Rain on awnings</li><li>The first page of a new notebook</li><li>Anything that glints</li><li>Cake crumbs, 6 a.m., good pens</li></ul></div>
      <div><h3>Can’t stand</h3><ul><li>Blank pages that stay blank</li><li>Losing things (hence backups)</li><li>Being called a crow</li><li>“Dear Diary” (too stiff)</li></ul></div>
    </div>
  </div>
</div></section>

<section class="band alt" id="anatomy"><div class="wrap">
  <div class="sec-head"><h2>Anatomy</h2><p class="lead">What makes Nib look like Nib. If a drawing keeps these eight things, it’s on-model.</p></div>
  <div class="anat">
    <div class="anat-art">{{ANATOMY_SVG}}</div>
    <div>
      <ol class="callouts">{{ANATOMY_LIST}}</ol>
      <div class="rules-mini">
        <div><b>1 : 1.25</b><span>Body is a soft egg, a bit taller than wide. Head and body are one shape.</span></div>
        <div><b>1/40</b><span>Outline weight is a fortieth of the body height. It never changes between poses.</span></div>
        <div><b>3 parts</b><span>Wings and tail are separate parts, so they move. Wing tips double as hands.</span></div>
      </div>
    </div>
  </div>
  <ul class="swatches">{{SWATCHES}}</ul>
</div></section>

<section class="band" id="expressions"><div class="wrap">
  <div class="sec-head"><h2>Expressions</h2><p class="lead">Head-and-shoulders crops for avatars, notifications, reactions and stickers. The eyes do almost all the work. Each one is also animated in the app (see Animations).</p></div>
  <div class="grid">{{FACES}}</div>
</div></section>

<section class="band alt" id="poses"><div class="wrap">
  <div class="sec-head"><h2>Poses</h2><p class="lead">Full-body poses with where each one fits. Every pose has a plain and a sticker version (white outline) for dark backgrounds and photos.</p></div>
  <div class="grid poses">{{POSES}}</div>
</div></section>

<section class="band" id="animations"><div class="wrap">
  <div class="sec-head"><h2>Animations</h2><p class="lead">Built into the app as one Flutter widget, drawn in code from the same parts, so Nib stays sharp at any size and switches to the sticker outline in dark mode.</p></div>
  <h3 class="sub">Poses</h3>
  <div class="grid poses">{{ANIMS}}</div>
  <h3 class="sub">Expressions</h3>
  <p class="lead sub-lead">Every expression is also a looping full-body animation; wings and tail join in. Pass <code>closeUp: true</code> for a head-and-shoulders crop at avatar sizes.</p>
  <div class="grid poses">{{FACE_ANIMS}}</div>
  <h3 class="sub">Transitions</h3>
  <div class="trans">
    <div class="stage anim"><img src="animations/nib-transition-demo.gif" alt="Nib going from idle to celebrate, back to idle, then happy" width="240" height="240" loading="lazy"></div>
    <div><p class="lead">Every switch blends from wherever Nib is: wings and body ease into the new pose, props cross-fade, and a change of eyes hides behind a blink. A <code>NibController</code> chains motions.</p>
<pre>final nib = NibController();
NibMascot(controller: nib)               // starts idle

nib.react(NibAnimation.celebrate);       // celebrate, then back to idle

await nib.play(NibAnimation.celebrate);  // or step by step
await nib.play(NibAnimation.idle, cycles: 1);
nib.play(NibExpression.happy);           // loops until the next play

nib.sequence([NibAnimation.celebrate, NibAnimation.idle, NibExpression.happy]);</pre></div>
  </div>
  <pre class="usage">import 'package:chirp_journal/widgets/nib/nib_mascot.dart';

// loops
const NibMascot(animation: NibAnimation.peek, size: 180)

// plays once, then breathes and blinks in its final pose
NibMascot(
  animation: NibAnimation.saved,
  onComplete: () =&gt; Navigator.of(context).pop(),
)

// expressions: full body, or a close-up for avatars
const NibMascot.expression(NibExpression.curious, size: 140)
const NibMascot.expression(NibExpression.wink, closeUp: true, size: 40)</pre>
</div></section>

<section class="band alt" id="voice"><div class="wrap voice">
  <div>
    <h2>How Nib talks</h2>
    <p class="lead">Short, warm, specific. Nib notices small things and never guilt-trips. “Shiny” is the signature word, so use it once per message at most.</p>
    <div class="isnt">
      <div><h3>Nib is</h3><ul><li>Curious about the little stuff</li><li>Encouraging, never pushy</li><li>A bit cheeky</li><li>Discreet with secrets</li></ul></div>
      <div><h3>Nib isn’t</h3><ul><li>Preachy or “wellness-y”</li><li>Guilt-tripping about streaks</li><li>Sarcastic at the user’s expense</li><li>Nosy about entries</li></ul></div>
    </div>
  </div>
  <table class="stack"><thead><tr><th>Moment</th><th>Nib says</th></tr></thead><tbody>{{VOICE}}</tbody></table>
</div></section>

<section class="band" id="in-use"><div class="wrap">
  <div class="sec-head"><h2>In use</h2><p class="lead">Sample layouts made only from the files in this folder. The thumbnail and the post are also exported as PNGs in examples/.</p></div>
  <div class="uses">
    <div>{{THUMB}}<p class="use-cap"><b>Video thumbnail.</b> Sticker version on olive; Nib points at the headline (pose flipped).</p></div>
    <div>{{INSTA}}<p class="use-cap"><b>Prompt post.</b> Cream ground, one big line, Nib in a corner.</p></div>
  </div>
  <div class="uses-r">
    <div>{{PHONE}}<p class="use-cap"><b>App empty state.</b> “Peekaboo” sits on the edge of the content area.</p></div>
    <div>{{NOTIF}}<p class="use-cap"><b>Notifications.</b> Face crops work down to 40px.</p>
      {{LOCK}}<p class="use-cap"><b>Lock screen.</b> Sticker version on a dark ground.</p></div>
  </div>
</div></section>

<section class="band alt" id="rules"><div class="wrap">
  <h2 style="margin-bottom:28px">Rules</h2>
  <div class="dodont">
    <div class="rule"><div class="face">{{DO_FACE}}</div><div><h3>Do</h3><ul>
      <li>Keep the nib crest, white belly, shoulder patches and teal tips in every drawing.</li>
      <li>Use the sticker version on photos, dark mode and olive backgrounds.</li>
      <li>Give Nib real app things to hold: the journal, the pen, a shiny memory.</li>
      <li>Flip Nib horizontally to face your headline. That’s fine.</li>
      <li>Use face crops below 64px; full poses read from 96px up.</li>
    </ul></div></div>
    <div class="rule"><div class="face">{{DONT_FACE}}</div><div><h3>Don’t</h3><ul>
      <li>Recolour the plumage, stretch, squash or drop the outline.</li>
      <li>Show Nib reading or peeking at someone’s entries.</li>
      <li>Use Nib to shame a missed day or a broken streak.</li>
      <li>Put the plain version on a busy photo or a dark ground.</li>
      <li>Show more than one Nib, except for “two for joy” moments.</li>
    </ul></div></div>
  </div>
  <div class="sizes" aria-label="Minimum sizes">
    <figure><div class="s" style="width:40px">{{SIZE_FACE}}</div>40px face</figure>
    <figure><div class="s" style="width:64px">{{SIZE_FACE}}</div>64px face</figure>
    <figure><div class="s" style="width:96px">{{SIZE_POSE}}</div>96px pose</figure>
    <figure><div class="s" style="width:160px">{{SIZE_POSE}}</div>160px pose</figure>
  </div>
</div></section>

<section class="band" id="files"><div class="wrap">
  <div class="sec-head"><h2>Files</h2><p class="lead">Everything lives in one folder, <code>mascot/</code>. Edit <code>src/build.py</code> and re-run it to add a pose; every file regenerates on-model.</p></div>
  <pre>{{TREE}}</pre>
</div></section>

<footer>Nib character sheet · Chirp Journal · regenerate with <code>python3 mascot/src/build.py --png</code></footer>
</body>
</html>
"""
