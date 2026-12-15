# Server AI: Nib and smart search for phones that can't run them

Date: 2026-12-15. Part of Phase 6. Approved by the user in chat on
2026-12-15, with both uses allowed and a separate switch for search.

## Intent

Someone with an older phone still gets someone to talk to, without their
words going to an AI company: their own Chirp server runs the models.

## Goals

1. A phone that can't run Nib can talk to Nib through the writer's server.
2. A phone that can't run the small models either can use smart search and
   Nib's memory through the server, behind its own switch.
3. Server owners choose whether their server does this at all.

## Non-goals

- Dictation (Whistle) and photo recognition (Mirage) on the server: the
  Cactus engine is only shipped for phones. Those phones keep their own
  recognizer, and search skips what's in photos.
- People pages made by the server. Name finding and page summaries read many
  entries, which neither consent covers. They stay on phones that run Nib.
- Moving phones that can run the models to the server.

## Anti-goals

- Anything going to the server before the writer accepted a sheet that names
  the server and says what it will see.
- A vault entry, or anything worked out from one, going to the server.
- Chats, entries or search text saved or logged on the server.
- Switching from phone to server, or back, without the writer knowing.

## Approaches

| | Trade-off |
|---|---|
| **A second, optional container with llama.cpp's server, behind the Chirp server** (chosen) | Off unless the owner adds it; the Chirp image stays small. One more container. |
| The models inside the Chirp server | One container, but every install gets native code and a much bigger image, and a crash in the model takes sync down. |
| The owner's own Ollama | No container to ship, but more setup, and a different model would lose the voice Nib was tested with. |

## Design

### Server (`chirp-journal-server`)

- `CHIRP_AI_URL` (unset by default) is the address of the AI container. When
  set, `/v1/info` lists the feature `ai`.
- `POST /v1/ai/chat` `{messages: [{role, content}], maxTokens}` answers
  `text/event-stream`: `{"text": "…"}` events, then `{"done": true}`, or
  `{"error": "ai_failed"}`, with a comment line every second so a phone that
  hung up is noticed. Same sampling as the phone (temperature 0.7,
  top-p 0.8, min-p 0.05, repeat penalty 1.1, thinking off). `maxTokens` 0
  only reads the prompt (Nib getting ready).
- `POST /v1/ai/embed` `{texts: […]}` answers `{vectors: [[…]]}`, normalized,
  each text cut to 511 tokens (the phone reads 512).
- Sessions only; API keys get 403. Limits: 500 messages and 32,000 characters
  a chat, `maxTokens` 0–512, 16 texts of 8,000 characters, 3 AI requests at
  a time for each account (429 `busy`).
- The app hanging up stops the model.
- Nothing about a request is logged except method, path, status and time, as
  for every other endpoint. Errors from the AI container are logged by
  status only.
- The AI container: `ghcr.io/ggml-org/llama.cpp:server-b13258` (the
  published image nearest the app's b13298, which has none) with `ai/models.ini`: `chat` (the phone's Qwen3-1.7B) and
  `embed` (the phone's multilingual-e5-small), from the same pinned Hugging
  Face commits. No published port. Models unload after 5 idle minutes, which
  also forgets the last chat. Prompt logging, slot listing and the RAM
  prompt cache are off.
- The owner may swap the `chat` model in `ai/models.ini`. `embed` must stay
  the same as the phone's, since vectors are compared with each other.
- Admins see whether AI is on in the web page's Server tab.

### App

- **When it's offered.** Only when the phone can't run the tier because of
  memory or processor (not free space, which the writer can fix), the phone
  is signed in to a server that lists `ai`, and the connection is HTTPS or
  the home network.
- **The sheet** replaces the download sheet in that case. It names the
  server. For Nib: what you say to Nib, your latest mood and writing style,
  and parts of up to three past entries and people pages that fit what you
  said. For search: the text of every entry, once, then each entry you
  change and what you search for. Both: never the vault, nothing is kept,
  and whoever runs the server could read it while it works.
- **Two consents**, kept on the phone and tied to the server's address and
  account. Another server, or switching AI off, asks again.
- **Settings › AI**: "Nib on your server" and "Smart search on your server"
  switches for what the phone can't run. "Nothing you write leaves it" shows
  only while that's true.
- **The vault.** `AiService` is the one door. `embed(private: true)` never
  uses the server, and `chat` uses it only for callers that ask
  (`allowServer`), which is only Nib's chat. On the server Nib's recall and
  latest mood leave out vault entries even while it's unlocked.
- **The helpline check** stays on the phone. A message it answers itself
  isn't sent then, but is part of the chat Nib reads with the next message.
- **Search data** (the vectors) stays in the phone's index, as today.
- **Offline or failing**: Nib "needs a rest"; search falls back to words.

## Left to the builder

File layout, copy details (the user reviews wording before release), the web
page row.
