# Sterna

KDE Plasma 6 applet and Tern plugin showing AI provider usage (from omp and the upstream `codexbar` CLI), live coding-agent sessions and set-aside sessions.

Identities: applet `io.github.materemias.sterna`, Tern plugin `sterna`, URL scheme `sterna://`. Our state lives in `$XDG_STATE_HOME/sterna` (`contents/scripts/state_paths.py`). `~/.codexbar/` belongs to the CodexBar CLI; only read its `config.json`.

Formerly CodexBar AgentView (`codexbar-agentview`, earlier `codexbar`). Those names stay only where they migrate old installs: `state_paths.FORMER_NAME`, the settings carry-over at the top of `tern/host.luau`, `FORMER_ID`, `relink` and the widget bar rename in `sterna_update.py`, the `LEGACY_*` and `FORMER_*` names in `install_integration.py`, and the upgrade sections of the README and `docs/plasma.md`. `tern/window.luau` accepts `codexbar-agentview://card/` links for 2.0 only; remove that in 2.1. A CodexBar mention anywhere else means the upstream CLI.

## Architecture

- `sterna_fetch.py` is the only provider normalization path and `contents/config/main.xml` the only config schema; extend them rather than adding another.
- QML never writes `agents.json`; dismissal goes through `sterna_agents.py --dismiss` under the writer lock.
- Run processes from QML through `native/` (`QProcess`): unique executable DataSource names make Plasma's metadata grow.
- Usage fetches are expensive: each is a Claude OAuth call, and a rate-limited one starts a real Claude Code session. The applet polls; the Tern plugin reads the cache and fetches only when nothing measured usage for 2 × `refreshSeconds`. The `fetch_claim` lock keeps every poller to one fetch per provider per interval.
- Meridian is optional and read once per refresh (`_Meridian` in `sterna_fetch.py`). Every Claude fact (roster, usage, saved resets, email, plan) is Meridian first, then omp, then the login directory, then Anthropic or the CLI; per-login-directory facts go through `_ClaudeLogin` on the Meridian and CLI paths, so add new ones there. Saved resets need Meridian 1.87+, else one Anthropic ask per account per hour. Its ChatGPT seats add Codex accounts; omp's or the CLI's reading wins per email. A missing CLI is fatal only when Meridian and omp served nothing either. Keep the Meridian compatibility table in `docs/usage.md` current.
- omp is the first usage source for Claude (after Meridian), Codex, z.ai and OpenCode Go: `_Omp` runs one `omp usage --json` per refresh, mapped by `_omp_record`. The CLI serves the rest, and these whenever omp reports no usable account. The `ompUsage` setting (both frontends) passes `--usage-source codexbar` to skip omp.
- The Tern plugin passes `--tern` to `sterna_focus.py`, which skips every KWin step.
- Providers are detected, not fixed: the helper's `detected` list (`_detected_providers`, plus the providers omp last reported, saved in the usage cache) drives both frontends; each stores only an opt-out list, `disabledProviders`. Providers omp reports beyond the known seven keep omp's id and render generically.

## Development

- Run the Python tests with `python tests/run.py`: parallel workers, slowest tests first from the times it saves in `tests/.durations.json`, about 3 s against 50 s for `unittest discover`; pass module, class or test names to narrow it, `--durations N` to list the slowest. Keep any single test under about 2 s: the slowest test sets the run's wall time.
- The native plugin can't be replaced while Plasma runs it: `systemctl --user stop plasma-plasmashell.service`, `kpackagetool6 -t Plasma/Applet -u build/package`, then start. `kquitapp6` returns before plasmashell exits, and the restart leaves the panel down.
- `plasmoidviewer` is unreliable on Wayland; check changes in the real panel.
- Test `tern/` changes on a scratch daemon: `tern --control <sock> <dir>` with `TERN_DAEMON_SOCKET` set to a scratch socket and `XDG_STATE_HOME` to a scratch dir, driven by `tern ctl --control <sock>`. Without the scratch state, its host ticks the real `waiting.json`. On the user's daemon, `ctl` input reaches their focused pane.
- Windows: the helpers go through `state_paths` for locks, private files, `replace` and directory fsync (Windows can't replace a file a Python reader holds open). Test on the `win11kvm` VM over `ssh` (PowerShell is its shell; Python is `py`/`python`, never the Store's `python3`): copy the working tree with `tar czf - $(git ls-files -co --exclude-standard) | ssh win11kvm 'tar xzf - -C <dir>'`, run `python tests/run.py -j 8`, delete the folder after. Over SSH there is no desktop: a Tern daemon (`TERN_DAEMON_SOCKET` must be a `\\.\pipe\…` named pipe) and `omp --mode rpc` work; windows don't.
- After visible UI changes, re-render the films in `film/`.
- `tern/host.luau` sits at Luau's 200 top-level locals. `luau-compile` and the Luau checks still pass past it, but Tern fails to load the plugin ("Out of local registers"); add code inside existing functions or tables, and confirm with `tern plugin list` on a scratch daemon.
- Ship docs updates in the same change as the feature: the README holds highlights per capability and links to one page each (`docs/sessions.md`, `docs/waiting.md`, `docs/usage.md`), where the detail lives.
- Commit with Conventional Commits (`feat(scope): …`, `fix`, `docs`, `ci`, `refactor`, `test`, `chore`), one change per commit. History before October 2026 uses plain sentences; don't copy it.

## Invariants

- Provider order everywhere: Claude, Codex, z.ai, OpenCode Go, OpenRouter, Kilo, TypeSafe.
- Tray meter keys are persisted config: `codex:<window>` / `claude:<window>` (legacy, every account) and `codex:<encoded-email>:<window>` / `claude:<encoded-email>:<window>`.
- Codex Spark windows are filtered out on purpose.
- OpenCode Go uses the `api` source; the CLI's `local` estimate is far off and only a fallback.
- Processes whose session cannot be resolved stay listed as `untracked`.
- Not listed: Claude Code agent-view tasks (`claude daemon`), omp/pi under `--mode rpc|json`, omp `__advisor.*.jsonl` sidecars.
- Launch resumes a history row only when its saved command matches `_resume_command` and the session is not live. Teleport resumes only after the kitty agent exited: a session file has one live writer.
- Filtering toggles row `visible`; Repeater models stay unfiltered so typing does not rebuild delegates.
- Plasma clamps popup height: keep usage sections compact.
- Claude OAuth fetches take about 16 s; keep the helper timeout at 30 s or more.
- Plasma and Tern run separate copies of `sterna_agents.py` on one `agents.json`. Bump `WRITER_REVISION` when a sweep's output changes meaning; an older copy then refuses to overwrite it.
