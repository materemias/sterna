# Invariants

Rules a change can break without an error or an obvious hint in the code. Each
gives its reason and where to check it. What the waits do for the user is in
[Session lifecycle](session-lifecycle.md).

Paths: `host`, `window`, `rail` and `common` are `tern/*.luau`; Python helpers
are in `contents/scripts/`; `waitingfor.ts` is in `omp-extension/`. Test names
drop their `test_` prefix.

## Plugin state (`tern.kv`)

- Only the host half calls `tern.kv.set`. The window half writes through `common.store`, and either half may read both. Tern 1.0.4's `kv.json` lost 4 of 1,200 concurrent writes. (`window_half_never_sets_tern_kv`)
- A store read that meets half a file keeps the last good value, or takes the key's spare file after a restart, because `tern.fs.write` isn't atomic. Write the spare first, so one of the two is always whole. (`common.store`; "store: a file cut short gives the last value…", "store: a crash while the file is written…")
- Write one file of a store key at a time, and answer reads from memory until the write is done. `tern.fs.write` runs off-thread in no order since Tern 1.0.8: of 200 keys set twice in a row, 20 kept the older value and 169 gave it when read at once. A failed write reaches only its `:next`, never the caller. (`write` in `common`; "store: quick sets of a key…", "store: an unchanged value isn't written…")
- Give each window its own store key for what it reads, changes and saves, because two windows would overwrite each other in a shared map. (`marks`; "marks of closed panes go, and windows don't touch each other's")
- Setting a store key to nil keeps its file, without a value. Deleting the file would bring back what an older build left in `tern.kv`. (`common.store.set`)
- The host publishes a key only when its encoded value changed, because every VM rereads the whole `kv.json`. Leave clock fields such as `now` out of the comparison. (`applyWaiting`, `publishSummary` in `host`)
- Copy a table from `tern.kv` by iterating, since Tern protects it and `table.clone` refuses it. (`frozen` in `common`)
- JSON null decodes to `tern.json.null`, which is truthy. Pass fields from a helper through `common.val` before testing them.
- Leases and holds use `os.clock()`, which every VM on the machine shares and the wall clock can't move. A lease further ahead than `LEASE_S` predates a reboot and counts as none. Both halves define `LEASE_S`, so change them together. (`leading` in `window`, `LEASE_S` in `host`)

## Host and window halves

- Pane ids belong to one Tern daemon. Pass `--daemon` with a pane event or add, and filter rows with `ours`, or an event ends another daemon's wait on the same number. (`tern_host_checks.luau`: "colliding pane numbers…", "jobPanes…")
- A window attached to a remote host runs this plugin on its own machine. Check `onLocalHost` before acting on a pane id, and again after every async call. (`tern_window_checks.luau`: "lead: a window on a remote host…")
- Only a window knows whether a pane is parked, and only the host knows that a pane is gone from every window. Neither can decide the other's question. (`publishPanes` in `window`, `reconcilePanes` in `host`)
- Wrap a layout change that follows the dashboard in `afterRestore`. The pending restore refuses once other blocks opened or closed, and it would park an unparked pane again. (`window`)
- Set `sidebarRows` before `sidebarRevision`, because the revision tells the window that new rows are there. (`store:publishSidebar` in `host`)
- Put a prompt in a sidebar row only while a sidebar is open, and a recap only when the setting allows it too. The rows are otherwise published with no one looking. (`store:sidebarRows`; `tern_host_checks.luau`: "sidebar preferences survive refresh and reset without exposing hidden recaps")
- Tern reports only agent blocks, and `agent_finished` only when the agent reports its turn's result. Take `working` to `idle` as an end too, and read agents in shell panes from `sidebarRows`. (`marks.watch`; `tern_window_checks.luau`: "a background agent's finish marks its row…")
- Try a new default key on a scratch Tern and look for `plugin bind left out` in its log. Tern drops a chord its preset owns, and the command then has no key.
- After a confirmation, compare the session and wait ids again before stopping anything. The question can outlive what it asked about. (`tern_window_checks.luau`: "dashboard Stop cannot end a wait added or replaced while confirming")

## Sweeps and `agents.json`

- Every write of `agents.json`, a dismissal too, goes through `sterna_agents.py` under `_aggregate_lock`. The applet and Tern both sweep, and an unlocked write loses rows. (`qml_never_writes_agents_json` in `test_repo_rules.py`)
- Bump `WRITER_REVISION` when a sweep's output changes meaning. An older installed copy would otherwise overwrite the newer one's file. (`an_older_writer_leaves_a_newer_ones_snapshot_alone`)
- Bump `_CACHE_VERSION` when the parser state changes, or sweeps resume from checkpoints of the old shape. (`_locked_sweep`)
- Replace state files with `state_paths.write_file`. Readers take no lock, so they must never see half a file. (`atomic_write_is_mode_0600_valid_and_leaves_no_temporary`)
- Only `state_paths.py` reads `XDG_STATE_HOME`, and `host` and `waitingfor.ts` repeat its rule. If one drifts, that part reads an empty store. (`only_state_paths_reads_xdg_state_home`)
- A missing or stale scan means liveness is unknown. Treating it as "every session closed" reopens sessions that run. (`Agents`, `_agents_stale` in `sterna_waiting.py`; `unknown_liveness_flags_nothing`)

## Transcripts and peek

- Set `identityExact` only from proof, such as an open file, a resume argument or the extension's report. Resume and closing trust it, and a folder guess can name another process's session. (`provider_extractors_set_identity_exact_only_from_direct_sources`)
- Parse whole lines only, and resume from a checkpoint only when the prefix digest matches. Agents append while we read, and some rewrite the file in place. (`_read_transcript`; `append_rewrite_truncate_partial_and_rotation`)
- Keep `_PEEK_MSGS` and `_PEEK_CHARS` as bounds on every row. Each poll rereads the whole of `agents.json`. (`history_keeps_bounded_peek_turns`)
- Never parse saved peek text again. Its stretch markup is already resolved, so literal braces in a reply would vanish. (`saved_history_turns_are_never_reparsed`)
- An omp session can have several copies on disk. Follow the copy with the newest turn, unless the process holds a file open. (`omp_follows_a_copy_chain_to_its_newest_leaf`, `omp_holding_its_file_ignores_continuations`)

## History and search

- A process we can't identify never becomes a History row, and a pid that changes session id has not exited. Either would offer to resume a session that still runs. (`untracked_processes_never_become_history_on_reboot`, `identity_change_of_a_live_process_is_not_an_exit`)
- A session whose Tern pane hibernates has not exited. Tern stops its process and resumes it in the same pane, so its row stays in `agents`, without a pid, and its queued prompts wake that pane. Opening it anywhere else gives the session file two writers. (`a_session_whose_pane_hibernates_is_not_an_exit`, `a_hibernated_session_is_woken_in_its_pane_never_resumed_beside_it`)
- A Tern that fails or takes too long to list its panes ends no session. It may be restarting with every pane asleep, and a row in History could be opened a second time. (`a_failed_listing_leaves_a_sleeping_session_in_agents`, `a_stopped_daemon_ends_its_sessions_after_a_grace`)
- A session that ended with its Tern keeps `ternPane` in its History row until a Tern answers. Tern restores sleeping panes when it starts again, also after a reboot, so no prompt reopens the session before that, however long it takes. (`a_session_asleep_since_before_tern_stopped_comes_back_from_history`, `a_prompt_waits_until_tern_says_whether_its_session_sleeps`, `a_guess_does_not_take_a_session_from_its_undecided_row`)
- Launch and Restore all of such a row start Tern and ask it first. A session it holds comes back in its pane, and only one it no longer has opens in a new tab. (`a_session_its_tern_holds_comes_back_in_its_pane`, `a_session_its_tern_lost_opens_in_a_new_tab`)
- An awake pane of a Tern that started under a minute ago decides nothing: its shell may still be about to run the session's agent. (`a_starting_tern_does_not_decide_an_awake_pane`, `a_starting_tern_gets_time_to_resume_the_agent_of_a_shown_pane`)
- A `tern` command reaches only one window's panes, so `tern_env` names the pane it is for, always with a daemon socket: Tern ignores a pane without one. A pane missing from another window's list looks closed, and its sleeping session would end. (`panes_of_every_tern_window_are_listed`, `a_pane_without_a_known_socket_is_looked_up_on_the_default_daemon`)
- Dismissing a row also records a skip for its session. Backfill from prompt history would bring the row back on the next sweep. (`dismissed_rows_stay_gone_and_older_sessions_do_not_refill`)
- The scan keeps `HISTORY_CAP` exits and the frontends trim to the user's setting. Trimming in the scan would delete rows another frontend shows. (`history_keeps_up_to_its_cap_whatever_the_caller`)
- The search index is a disposable cache. A search builds a missing or corrupt one again, and a change to its schema or to what it extracts needs a new `_VERSION`. (`history_search.py`)

## Waits

- `sterna_waiting.py` is the only writer of `waiting.json`, and other parts act through its CLI. Every save replaces the whole file, so a second writer drops waits. (`_transaction`; `two_processes_lose_no_update`)
- Every save of `waiting.json` is durable, heartbeats included, because a power cut during one would lose all waits. (`a_heartbeat_alone_is_saved_durably`)
- Refuse an unreadable `waiting.json`. Starting empty would erase the user's waits on the next save. (`unreadable_state_is_refused_not_replaced`)
- Run checks, `gh` and model calls outside the state lock, because every extension heartbeat waits for it. (`_tick`; `github_runs_outside_the_state_lock`)
- Call `_touch` on every change that a slow check must not overwrite. `_merge` drops a result whose `rev` is old. (`result_of_a_changed_wait_is_dropped`)
- Read fields added after a release with `.get`, because waits saved by older versions stay open for months. (`state_from_before_outcomes_still_shows`)
- A prompt goes out once, and a turn that was cut off gets one resend. On a resend the extension looks for the text in the transcript before sending. (`claimOne` in `waitingfor.ts`; `a_reboot_and_then_a_close_cut_the_turn_twice`)
- The agent never overwrites the user's sentence and never closes a session. (`agent_never_overwrites`; `the_tool_refuses_outside_tern`)
- A command check is an argv without a shell. A silent nonzero exit means "not yet"; one that writes to stderr is a failure. (`grep_style_miss_is_not_a_failure`, `a_command_line_runs_without_a_shell`)
- `waitingfor.ts` mirrors the limits of `_repeat_options` and waits longer than `SETTLE_IDLE_S` and `PROOF_TIMEOUT_S`. Change both files together. (constants at the top of `waitingfor.ts`)
- omp owns `session-pins.json`. Take omp's own lock and never replace a file you can't read, or the user's other pins go. (`_move_pin`; `the_lock_name_is_omps`, `an_unreadable_file_is_kept_not_replaced`)

## Ticks and leases

- One daemon ticks at a time. A skipped daemon still gets the actions on its own panes, since no other window can carry them out. (`another_daemon_stands_aside_while_one_ticks`, `a_skipped_tick_hands_a_daemon_the_actions_on_its_own_panes`)
- A tick claims only what its workers finish within `CHECK_CLAIM_S`, or the next tick runs the same check again. A longer check timeout means raising `JOB_WORST_S`. (`a_tick_claims_only_what_it_can_finish_in_time`)
- Keep `WAITING_TIMEOUT_MS` in `host` above `CHECK_CLAIM_S`. A killed tick loses the checks it claimed.
- Only a tick may set or clear the view's `error`. Any other command would hide that checking stopped. (`only_a_tick_sets_the_error`)
- Schedule the next tick before applying an answer, so one bad answer can't stop the ticks. (`tern_host_checks.luau`: "waitingTick: the next tick is due even when applying the answer fails")
- The outbox repeats an action until its ack lands, so carrying one out twice must be harmless. A resume and a toast aren't, so `waitingResumes` and `waitingToasts` remember them until the action leaves the outbox. (`runActions` in `window`)

## Resuming and closing sessions

- A session file has one live writer. Every launcher takes the startup reservation in `sterna_focus.py` first, whatever `agents.json` says. (`_session_operation`; `reserve_and_launch_share_one_startup_owner`)
- Release a reservation only when nothing was started. After an unclear dispatch leave it to expire, because the agent may be running. (`accepted_terminal_timeout_keeps_reservation_for_retry`)
- An expired reservation doesn't prove the writer is gone. Check the processes again. (`expired_reservation_does_not_treat_unresolved_writer_as_absent`)
- Keep `RESERVE_BLOCKED_S` in `window` below `RESUME_GRACE_S` in `sterna_waiting.py`, or the CLI gives up while the window still retries. `RESERVE_LOST_S` includes `SESSION_START_RESERVATION_SECONDS`.
- Before closing a pane, check the verdict, that something still checks the waits, that the agent is idle and that the pane runs the same session. A card on screen can be a minute old. (`cardAction`, `closeDone` in `window`)
- Teleport starts Tern before it ends the agent, and closes the kitty window last. A failure must leave the session reachable. (`failed_tern_launch_leaves_the_kitty_window_open`)

## Usage readings and credentials

- Every automatic fetch passes `--min-interval`. The shared claim keeps the applet and each daemon from spending the same rate limit. (`fetchUsage` in `host`; `a_claim_covers_only_the_providers_fetched`)
- A caller's process timeout must exceed the run's budget, `2 * --timeout + FETCH_BUDGET_MARGIN`: 80 s by default against Tern's 90 s. A killed run saves nothing. (`main` in `sterna_fetch.py`; `usage_fetch_timeouts_cover_a_claude_oauth_fetch` checks only a 30 s floor)
- Serving a cached reading never renews its time, and a `sourceStale` one stays last-known. Old numbers would pass as current. (`shared_freshness_uses_requesting_cadence_without_renewing_measurement`)
- Compare login scopes again after the fetch and drop results if they changed. The user can switch accounts during it. (`mid_fetch_account_switch_discards_success_and_failure`)
- Ask Meridian for Claude before Anthropic. Its usage endpoint limits per token, and Meridian already polls it. (`running_meridian_supplies_every_profile_without_the_cli`)
- Send credentials to the HTTP worker over stdin and store only fingerprints. Argv shows in the process list. (`_usage_cache_scopes`, `_http_worker` in `sterna_fetch.py`)
- `~/.codexbar/` belongs to the CodexBar CLI. Read only its `config.json`. (`codexbar_cli_directory_is_read_for_config_json_only`)
- Provider order is written in four files, and `USAGE_WIDGETS` in `window` repeats it without a test. (`every_frontend_lists_providers_in_the_helper_order`)

## GitHub calls

- The helpers only read GitHub. Merging, replying and pushing belong to the agent or the user. (`waiting_github.py`)
- PR lookups run only while the sidebar or an Agents list that shows them is open, and their result is advisory. A failed lookup must not change a wait or block a row. (`store:refreshPrs` in `host`; `tern_host_checks.luau`: "pull requests are looked up only for an open sidebar…")
- Classify each `gh` failure as transient or not. Transient ones retry without counting. Counting them would hand every wait to the user during an outage. (`GhError`; `other_failures_are_not_transient`, `five_hard_errors_but_not_transient_ones`)
- `ready` needs a GraphQL read. The REST fallback shows no checks or threads, so it must never fire it. (`ready_cannot_fire_on_rest`)
- A failed first poll leaves the baseline open, or the next one reports every old comment as news. A REST-only one does too, because REST can't see the comments. (`failed_poll_keeps_the_baseline_pending`, `rest_polls_leave_the_rest_of_the_baseline_to_graphql`)
- Requirements we couldn't read are unknown, not empty. (`unknown_required_checks_never_read_as_none`)

## Platforms

- Take locks through `state_paths.lock`, on a file beside the data. Windows byte-range locks are mandatory and would block readers. (`_LOCK_OFFSET`)
- Close a temporary file before renaming or deleting it, and rename with `state_paths.replace`. Windows refuses both on an open file. (`a_reader_briefly_holding_the_file_delays_the_write`)
- Build resume commands in `_resume_command` only. Windows gets PowerShell 5.1, which has no `&&` and other quoting. (`windows_resume_commands_are_powershell_lines`)
- Windows can't list open files and keeps dead parents' pids. Identity there comes from the extension's report, and a parent younger than its child is not one. (`a_parent_younger_than_its_child_is_not_its_parent`)
- Process readers in `proc_darwin.py` and `proc_windows.py` return empty for a process they can't read, because one protected process must not fail the sweep. (`missing_and_protected_processes_read_as_empty`)
- Launch Python through `pythonPath` in `host`. `python3` is the Store's stub on Windows and may be an old Apple shim on macOS. On Windows it also turns on UTF-8 mode, as the omp extension's `PYTHON` does, or Python decodes the UTF-8 that `tern` prints in the ANSI code page. (`windows_helpers_run_in_utf8_mode`)
- Read a command check's output as UTF-8, else in the Windows code page, whatever mode Python runs in. A check may start any program, and an undecodable character would keep a wait from firing. (`command_output_reads_as_utf8_else_the_windows_code_page`)

## Luau register limit

- `host` and `window` sit near Luau's 200-local limit, and Tern reserves two more than `luau-compile` counts. Put new code in a `require`d module or on an existing table. (`halves_fit_tern_local_register_limit`)
