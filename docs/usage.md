# Usage

Every AI provider account you are logged in to, in one place: how much of each
window is used, when it resets, and whether you are on pace to run out before
it does. Tern shows it on its Usage tab (`Ctrl+Alt+U`) and in the widget bar,
the Plasma widget in its popup and as rings in the panel.

![Tern's Usage tab](tern/usage.png)

- [What it shows](#what-it-shows)
- [Providers](#providers)
- [Where usage comes from](#where-usage-comes-from)
- [Provider credentials](#provider-credentials)
- [Meridian](#meridian)

## What it shows

- **Meters per provider.** Bars with percent used and reset countdown. Balance
  providers (OpenRouter, Kilo, TypeSafe) show what is left instead. A Claude
  window nobody has used since its reset reads `not started · resets 5h after
  first use`: Anthropic starts the next window on the first message.
- **Pace.** Each bar has a tick where even use would sit right now, and the
  reset line adds `proj N%`, the usage at reset if the current rate holds.
  Bars stay green while you are behind the tick, whatever the percentage.
  Four hours into a 5h window the tick is at 80%, so 79% is green, 81% yellow,
  87% orange and 94% red.
- **Several Codex accounts.** One card, one row per account, and a combined
  bar that pools them in Plus allowances (Pro counts as 20).
- **Several Claude accounts.** One card with a row per account, email and
  plan (Claude Team, Claude Max 5x), and combined 5h and 7d bars that pool
  them in Pro allowances (Max 5x and Team seats on the 5x tier count as 5,
  Max 20x as 20).
- **Recent usage.** 7d bars highlight what the last 24 hours used, 5h bars the
  last hour, e.g. `13% in last 24h`.
- **Saved resets.** Claude and Codex show unused reset credits and when the
  soonest expires.
- **omp rotation.** When omp's `sub-rotate` extension rotates Claude
  (Meridian profiles) or Codex accounts, the card header shows its operating
  mode and rule (`omp · auto FILL`), and each account is marked 🟢 open or
  🔒 closed. Read from `~/.omp/agent/sub-rotate/{meridian,codex}-state.json`;
  without a state file nothing is shown.
- **Codex reset forecast** from [codex-reset.com](https://codex-reset.com):
  announced, likely with a chance, or unknown with how long it has been.
- **Last known.** When a refresh fails, the last reading stays, muted and
  marked with its time. A single failed Meridian poll on a reading under
  10 minutes old shows no error, since Meridian retries on its own.
- **Shared refreshes.** Plasma and Tern coordinate usage fetches so overlapping
  polls reuse the same reading within the configured refresh interval.
  Recent successful shared readings still drive usage warnings in Plasma.
  Refresh now and CLI changes fetch immediately.
- **Warnings.** A desktop alert at 80% and 95%, or earlier when the pace says
  the window runs out before it resets, once a quarter of the window has
  passed. Alerts from one refresh arrive as one notification. Plasma only.
- **Widgets.** In Tern, Claude, Codex and every other known provider have a
  widget for the widget bar; see the README's
  [Widget bar](../README.md#widget-bar-tern).
- **Optional.** Usage tracking is on by default. Turn it off when you track
  usage elsewhere: Plasma's **Track usage** switch (Settings → Backend), or
  Tern's **Usage tracking** (Settings → General). Off, nothing fetches usage
  and no meters, cards or alerts show; Agents, History and Waiting work as
  before. When it's on but neither omp nor the `codexbar` CLI serves anything,
  the usage area says what to install and offers to turn tracking off.

## Providers

The widget and Tern list only the providers they detect: a login or key for
one of the providers below, or any provider `omp usage` reports. Each gets a
switch in Settings › Providers, on when first detected. A provider whose login
is gone drops off the list until it comes back.

These are the providers I use and have tested. Any other provider omp reports,
such as GitHub Copilot, gets a generic card with its windows by length, and no
Tern widget.

| Provider | Auth | Shows |
| --- | --- | --- |
| Claude | OAuth: Meridian profiles, else omp's logins, else `~/.claude` | 5h and 7d per account, plus Claude Design and Daily Routines |
| Codex | OAuth: omp's logins, else `~/.codex/auth.json`; plus Meridian's ChatGPT seats | 5h and weekly per account, plus Reserve 7d |
| z.ai | omp's login, else `ZAI_API_KEY` | 5h and monthly |
| OpenCode Go | omp's login, else `apiKey` in config | 5h, 7d and monthly |
| OpenRouter | `apiKey` in config | Balance; a bar when the key has a limit |
| Kilo | `apiKey` in config | Credit balance |
| TypeSafe | `cookieHeader` in config | Credit balance |

## Where usage comes from

omp comes first for Claude, Codex, z.ai and OpenCode Go: one `omp usage
--json` per refresh reads every account you logged in to with omp's `/login`.
Claude still reads a running Meridian before omp. The `codexbar` CLI serves
OpenRouter, Kilo and TypeSafe, and takes over a provider omp has no usable
account for, including when omp is not installed. The Plasma widget and Tern
find omp on the `PATH` they start with.

To read everything through the CLI, turn off **Read usage from omp first** in
the widget's Backend settings, or **Usage from omp** in Tern's General settings.

The `codexbar` CLI has no Windows build, so on Windows usage comes from omp and
Meridian only.

## Provider credentials

Plasma does not see keys exported in your shell profile, so put them in
`~/.codexbar/config.json`, which the `codexbar` CLI reads:

```json
{
  "version": 1,
  "providers": [
    {"id": "codex", "enabled": true, "codexProfileHomePaths": ["~/.codex-pro"]},
    {"id": "zai",   "enabled": true, "apiKey": "<from https://z.ai/manage-apikey/apikey>"},
    {"id": "opencodego", "enabled": true, "apiKey": "<your opencode-go key, see ~/.local/share/opencode/auth.json>"},
    {"id": "kilo",  "enabled": true, "apiKey": "<from app.kilo.ai>"},
    {"id": "openrouter", "enabled": true, "apiKey": "<management key from https://openrouter.ai/settings/keys>"},
    {"id": "typesafe", "enabled": true, "cookieSource": "manual", "cookieHeader": "<Cookie: header copied from https://console.typesafe.ai/settings/billing>"}
  ]
}
```

Then `chmod 600 ~/.codexbar/config.json`.

- **More Codex accounts.** Log in to each in omp, or to a separate home with
  `CODEX_HOME=~/.codex-pro codex login` and list it in `codexProfileHomePaths`.
  A running Meridian's ChatGPT seats are added too (see [Meridian](#meridian)).
- **More Claude accounts** come from Meridian profiles, in this order:
  1. A running Meridian's local API (`127.0.0.1:$MERIDIAN_PORT`, default
     3456). It already polls Anthropic's usage endpoint, which rate-limits
     per access token, so the widget reads usage from Meridian. Meridian 1.87
     and later also list saved resets; with an older one the widget asks
     Anthropic for them at most once an hour per account.
  2. If Meridian is not answering, omp's Claude logins.
  3. Without those, the CLI runs once per login directory in
     `~/.config/meridian/profiles.json`, with `CLAUDE_CONFIG_DIR` set to it.
  4. Without profiles, the single login in `~/.claude`, or
     `CLAUDE_CONFIG_DIR` when set.
- **OpenRouter** needs a management key; a plain inference key gets HTTP 403
  on the credits endpoint.
- **TypeSafe** (CLI 0.64.0+) has no API. On Linux, copy the `Cookie:` header
  of a signed-in billing page request from your browser's dev tools. Paste a
  fresh one when the row says the session expired.

## Meridian

[Meridian](https://github.com/rynfar/meridian) is optional. Every Claude fact
the widget shows (accounts, usage, saved resets, email and plan) comes from a
running Meridian first, then from omp, then from the login directory, and only
then from Anthropic or the `codexbar` CLI. Meridian already polls Anthropic's
usage endpoint, which rate-limits per access token, so reading its copy keeps
the widget from competing with it.

Set `MERIDIAN_PORT` (default 3456) and, when Meridian requires one,
`MERIDIAN_API_KEY` in the environment Plasma or Tern starts with.

| Meridian | `codexbar` CLI | Claude | Codex | Other providers |
| --- | --- | --- | --- | --- |
| Running | Installed | From Meridian | CLI accounts plus Meridian's ChatGPT seats; the CLI's reading wins for an account both know, since it carries Reserve and saved resets | From the CLI |
| Running | Missing | From Meridian | Meridian's ChatGPT seats | "CLI not found" |
| Stopped | Installed | The CLI once per login directory | From the CLI | From the CLI |
| Stopped | Missing | Last-known usage, with one error naming both | Last-known usage | Last-known usage |

Where omp serves a provider (see [Where usage comes from](#where-usage-comes-from)),
omp takes the CLI's place in this table, and a missing CLI only matters for the
rest.

### Compatibility

| Meridian | What the widget reads from it |
| --- | --- |
| 1.87.0+ | Everything below, plus saved resets (`bankedResets`): the widget makes no Anthropic call for Claude |
| 1.83.0 – 1.86.x | Claude profiles with usage, email and plan, and ChatGPT seats (added in 1.83.0) as Codex accounts. Saved resets come from Anthropic, at most once an hour per account |
| Older | Untested. Claude profiles may work; a field Meridian does not send comes from the login directory |

Tested live with 1.85.0; ChatGPT seats are tested only against Meridian's
documented response shape. A Meridian without profiles serves the local
`~/.claude` login, which the widget shows as one account.
