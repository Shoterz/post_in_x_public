# Post in X

Post in X is a native macOS app for turning rough ideas into editable X posts and threads. Write a brain dump, choose a format, generate three options, refine the result, attach media, and either copy it or post through a local browser session.

![Post in X macOS app](assets/post-in-x-demo.png)

The app runs on your Mac. Caption generation uses your local Codex CLI login by default, with optional API-provider fallbacks. X posting is handled by Playwright using a browser profile stored outside the repository.

## What it does

- Generates single posts or multi-post threads from rough notes.
- Detects the best preset automatically or lets you choose one.
- Supports workflow, tool, book, tech-news, and perspective presets.
- Accepts links, extra instructions, images, GIFs, or one video.
- Lets you refine, select, and edit generated copy.
- Includes copy, dry-run, and Post to X actions.
- Keeps your X login in a local persistent browser profile.

Media files are attached to the final post. The app does not inspect their contents.

## Requirements

- Apple Silicon Mac
- macOS 14 or newer
- Xcode Command Line Tools or Xcode
- Python 3
- Git
- A caption provider:
  - Codex CLI with a ChatGPT login, or
  - an OpenAI-compatible or Anthropic-compatible API key
- An X account if you want to use automated posting

## First-time setup

Clone the repository and run the setup script:

```bash
git clone https://github.com/Shoterz/post_in_x_public.git
cd post_in_x_public
bash setup.sh
```

The script checks your Mac, creates `venv`, installs Playwright and Chromium, creates a local voice example file, runs the Python tests, and builds the Swift app.

It does not log into Codex or X for you.

### 1. Configure caption generation

Codex CLI is the default provider. If `codex` is not installed, follow the [official Codex CLI guide](https://developers.openai.com/codex/cli/).

Then authenticate and confirm the session:

```bash
codex login
codex login status
```

`codex login` may start its own authentication flow. Run it yourself when you are ready.

Post in X uses `POST_IN_X_PROVIDER=auto` by default. Auto mode tries an available Codex login first, followed by configured API providers.

### 2. Log in to X once

Run:

```bash
./venv/bin/python login.py
```

A dedicated Playwright Chromium window opens. Log in to X, return to Terminal, and press Enter. The session is stored at:

```text
~/Library/Application Support/PostInX/browser-profile
```

That directory stays on your Mac and is not part of this repository.

### 3. Install the app

```bash
bash app/quick_install_dev.sh
```

This builds an ad-hoc-signed development app and installs it at `/Applications/Post in X.app`.

Launch it when ready:

```bash
open -a "Post in X"
```

## Using the app

1. Enter your rough idea in Brain dump.
2. Optionally add links, remarks, and media.
3. Leave Type on Auto or choose a preset.
4. Choose Single or Thread.
5. Choose Smart or Fast, then generate.
6. Select an option and edit it.
7. Add refinement feedback if the result needs another pass.
8. Use Dry run before your first live post.
9. Copy the result or use Post to X.

A thread cannot be posted while any item exceeds 280 characters. Media is attached to the first item in a thread.

## API-provider setup

Keep keys in environment variables. Never write a real key into this repository.

OpenAI-compatible provider:

```bash
export POST_IN_X_PROVIDER=openai
export POST_IN_X_API_KEY="your-api-key"
export POST_IN_X_API_BASE_URL="https://api.openai.com/v1"
export POST_IN_X_API_MODEL="your-model-id"
```

You may use `OPENAI_API_KEY` instead of `POST_IN_X_API_KEY`.

Anthropic-compatible provider:

```bash
export POST_IN_X_PROVIDER=anthropic
export POST_IN_X_ANTHROPIC_API_KEY="your-api-key"
export POST_IN_X_ANTHROPIC_BASE_URL="https://api.anthropic.com"
export POST_IN_X_ANTHROPIC_MODEL="your-model-id"
```

DeepSeek is supported through either compatible path by setting `DEEPSEEK_API_KEY` and the corresponding base URL.

Environment variables must be available to the app process. For the simplest local setup, use Codex CLI authentication.

## Command-line usage

Generate three single-post options:

```bash
./venv/bin/python gen_captions.py \
  --type auto \
  --topic "what I learned while shipping a small macOS app" \
  --count 3 \
  --model fast
```

Generate thread options:

```bash
./venv/bin/python gen_captions.py \
  --type workflow \
  --topic "the problem, what I tried, and what finally worked" \
  --mode thread \
  --count 3 \
  --model smart
```

Test the X composer without clicking the final post button:

```bash
./venv/bin/python post_caption.py \
  --caption "testing my local posting flow" \
  --dry-run
```

Post a caption after checking the dry run:

```bash
./venv/bin/python post_caption.py \
  --caption "shipping a small thing today"
```

Run `python gen_captions.py --help` or `python post_caption.py --help` for every option.

## Make the writing sound like you

The setup script creates `voice/examples_master.jsonl` from the public example. That local file is ignored by Git.

Replace the examples with writing you own, such as old posts or journal entries. Each line is JSON:

```json
{"text":"A writing sample goes here.","mode":"casual","topic":"shipping"}
```

You can also edit:

- `voice/style_distilled.md` for tone and cadence
- `voice/anti_patterns.md` for phrases and habits to avoid
- `presets/*.md` for post-specific rules

Keep private conversations and customer information out of anything you plan to commit.

## Troubleshooting

### `codex` is missing

Install the Codex CLI from the official guide, then run `codex login status`.

### Caption generation says no provider is configured

Run `codex login status`. If Codex is unavailable, configure one API-provider path and reopen the app from the same environment.

### Playwright cannot find Chromium

Run:

```bash
./venv/bin/playwright install chromium
```

### X redirects to login

Your saved session expired. Close any Playwright session using the PostInX profile, then run:

```bash
./venv/bin/python login.py
```

### Dry run or posting stops finding buttons

X changes its page structure regularly. Check `post_caption.py` and the current X composer selectors. Do not retry a live post repeatedly until dry-run works.

### macOS blocks the app

The development app is ad-hoc signed. In Finder, Control-click the app, choose Open, then confirm the one-time prompt.

## Development

Run the tests:

```bash
python3 -m unittest discover -s tests -v
```

Build the Swift package:

```bash
swift build --package-path app -c release
```

After editing Swift code, reinstall the development app:

```bash
bash app/quick_install_dev.sh
```

Main files:

```text
app/Sources/PostInX/       SwiftUI app
gen_captions.py            caption generation and provider routing
post_caption.py            X posting through Playwright
login.py                   one-time X browser-profile setup
presets/                   post-type instructions
voice/                     public voice rules and local sample template
tests/                     Python tests and public-release checks
```

## Privacy and account safety

- Do not commit `.env` files, API keys, browser profiles, or `voice/examples_master.jsonl`.
- Do not share Codex or X session files.
- Use dry-run before live posting.
- Review generated text yourself before publishing it.
- Browser automation can break when X changes its interface.
- You are responsible for complying with X and provider terms.

## License

MIT. See [LICENSE](LICENSE).
