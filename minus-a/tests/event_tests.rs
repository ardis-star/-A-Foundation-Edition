//! Comprehensive behavioural and diagnostic tests for first-class `event`
//! declarations, the runtime event dispatch/loop system, and coexistence with
//! numbered, parallel, and unnumbered `block` declarations.

mod support;

use support::*;

// ---------------------------------------------------------------------------
// 1. Parsing valid `event` declarations & automatic registration
// ---------------------------------------------------------------------------

#[test]
fn valid_event_declarations_parse_and_register_automatically() {
    assert_stdout(
        "event_registration_all_types",
        "struct Widget {
            id: string
            code: int
        }

        set play_button = Widget { id = \"play\", code = 1 }
        set volume_slider = Widget { id = \"volume\", code = 2 }
        set search_input = Widget { id = \"search\", code = 3 }
        set main_window = Widget { id = \"window\", code = 4 }

        event press(play_button) { aout(\"press\") }
        event release(play_button) { aout(\"release\") }
        event click(play_button) { aout(\"click\") }
        event key(\"Space\") { aout(\"key\") }
        event change(volume_slider) { aout(\"change\") }
        event submit(search_input) { aout(\"submit\") }
        event close(main_window) { aout(\"close\") }
        event resize(main_window) { aout(\"resize\") }

        block main(1) {
            aout(\"registered: \", A, @event_handler_count())
        }",
        "registered: 8\n",
    );
}

#[test]
fn event_only_program_compiles_registers_and_exits_cleanly() {
    // A program with `event` declarations and no `block` declarations is valid:
    // handlers register at startup, do not execute automatically, and exit 0.
    assert_stdout(
        "event_only_program",
        "set play_button = \"play\"
        event press(play_button) {
            aout(\"must not run\")
        }
        event key(\"Space\") {
            aout(\"must not run either\")
        }",
        "",
    );
}

// ---------------------------------------------------------------------------
// 2 & 3. Rejecting invalid syntax, event types, and targets
// ---------------------------------------------------------------------------

#[test]
fn invalid_event_syntax_produces_parse_diagnostics() {
    for (tag, src, needle) in [
        (
            "missing_type",
            "event (\"x\") { aout(\"a\") }",
            "expected an event type",
        ),
        (
            "missing_lparen",
            "event key \"Space\" { aout(\"a\") }",
            "'(' after the event type",
        ),
        (
            "missing_rparen",
            "event key(\"Space\" { aout(\"a\") }",
            "')' after the event target",
        ),
        (
            "missing_target",
            "event click() { aout(\"a\") }",
            "missing event target",
        ),
        (
            "two_targets",
            "event click(\"a\", \"b\") { aout(\"a\") }",
            "takes a single target",
        ),
        (
            "missing_body",
            "event key(\"Space\")",
            "'{' to open the body",
        ),
        (
            "unclosed_body",
            "event key(\"Space\") { aout(\"a\")",
            "missing '}'",
        ),
        (
            "bad_kind",
            "event drag(\"box\") { aout(\"a\") }",
            "unsupported event type 'drag'",
        ),
        (
            "pub_event",
            "pub event key(\"Space\") { aout(\"a\") }",
            "cannot be marked 'pub'",
        ),
        (
            "nested_in_reuse",
            "reuse f() {\n    event key(\"Space\") { aout(\"a\") }\n}\nblock main(1) { f() }",
            "top level",
        ),
    ] {
        let diag = compile_err(src);
        assert!(
            diag.contains("E_PARSE") && diag.contains(needle),
            "case '{}' expected E_PARSE containing '{}', got:\n{}",
            tag,
            needle,
            diag
        );
    }
}

#[test]
fn invalid_event_targets_and_uses_produce_semantic_or_type_diagnostics() {
    for (tag, src, code, needle) in [
        (
            "undef_target",
            "event press(unknown_widget) { aout(\"a\") }",
            "E_SEMANTIC",
            "undefined event target 'unknown_widget'",
        ),
        (
            "type_as_target",
            "struct Window { w: int }\nevent resize(Window) { aout(\"a\") }",
            "E_SEMANTIC",
            "is a type, not a target value",
        ),
        (
            "reuse_as_target",
            "reuse helper() { return 1 }\nevent click(helper) { aout(\"a\") }",
            "E_SEMANTIC",
            "is a reuse, not a target value",
        ),
        (
            "key_int_target",
            "set k = 65\nevent key(k) { aout(\"a\") }",
            "E_TYPE",
            "must be a string",
        ),
        (
            "key_struct_target",
            "struct Key { code: int }\nset k = Key { code = 1 }\nevent key(k) { aout(\"a\") }",
            "E_TYPE",
            "must be a string",
        ),
        (
            "array_target",
            "set items = [1, 2, 3]\nevent press(items) { aout(\"a\") }",
            "E_TYPE",
            "invalid target of type [int]",
        ),
        (
            "compare_events",
            "block main(1) {\n set a = @event_new(\"key\", \"Space\")\n set b = @event_new(\"key\", \"Space\")\n when a == b { aout(\"eq\") }\n}",
            "E_TYPE",
            "cannot compare event values",
        ),
    ] {
        let diag = compile_err(src);
        assert!(
            diag.contains(code) && diag.contains(needle),
            "case '{}' expected {} containing '{}', got:\n{}",
            tag,
            code,
            needle,
            diag
        );
    }
}

// ---------------------------------------------------------------------------
// 4 & 5. Registration without premature execution
// ---------------------------------------------------------------------------

#[test]
fn event_bodies_never_execute_unless_dispatched() {
    assert_stdout(
        "events_do_not_auto_run",
        "set play_button = \"play_btn\"
        set window = \"main_window\"

        event press(play_button) {
            aout(\"ERROR: press ran without dispatch\")
        }

        block setup(1) {
            aout(\"block 1 ran, handlers=\", A, @event_handler_count())
        }

        event key(\"Space\") {
            aout(\"ERROR: key ran without dispatch\")
        }

        block finish(2) {
            aout(\"block 2 ran\")
        }

        event close(window) {
            aout(\"ERROR: close ran without dispatch\")
        }",
        "block 1 ran, handlers=3\nblock 2 ran\n",
    );
}

// ---------------------------------------------------------------------------
// 6. Triggering `press`, `release`, and `click` events
// ---------------------------------------------------------------------------

#[test]
fn press_release_and_click_events_trigger_with_pointer_payload() {
    assert_stdout(
        "press_release_click",
        "struct Button {
            id: string
        }

        set play_button = Button { id = \"play\" }

        event press(play_button) {
            aout(A, event.type, \" \", A, event.target, \" @(\", A, event.x, \",\", A, event.y, \") btn=\", A, event.button)
        }

        event release(play_button) {
            aout(A, event.type, \" @(\", A, event.x, \",\", A, event.y, \")\")
        }

        event click(play_button) {
            aout(A, event.type, \" confirmed on \", A, play_button.id)
        }

        block main(1) {
            set p = @event_set_pointer(@event_new(\"press\", play_button), 140, 62, 1)
            set r = @event_set_pointer(@event_new(\"release\", play_button), 141, 63, 1)
            @event_dispatch(p)
            @event_dispatch(r)
            @event_emit(\"click\", play_button)
        }",
        "press play_button @(140,62) btn=1\nrelease @(141,63)\nclick confirmed on play\n",
    );
}

// ---------------------------------------------------------------------------
// 7. Triggering `key` events such as `"Space"`
// ---------------------------------------------------------------------------

#[test]
fn key_events_match_exact_key_name() {
    assert_stdout(
        "key_events_space_and_others",
        "setc paused = on

        event key(\"Space\") {
            when paused {
                paused = off
                aout(\"key=\", A, event.key, \" -> playing\")
            } anyelse {
                paused = on
                aout(\"key=\", A, event.key, \" -> paused\")
            }
        }

        event key(\"Escape\") {
            aout(\"escape pressed\")
        }

        block main(1) {
            set m1 = @event_emit(\"key\", \"Space\")
            aout(\"matched Space: \", A, m1)
            set m2 = @event_emit(\"key\", \"Tab\")
            aout(\"matched Tab: \", A, m2)
            set m3 = @event_emit(\"key\", \"Space\")
            aout(\"matched Space: \", A, m3)
            // Also verify @event_emit directly inside aout(...) does not deadlock!
            aout(\"inline Escape: \", A, @event_emit(\"key\", \"Escape\"))
        }",
        "key=Space -> playing\nmatched Space: 1\nmatched Tab: 0\nkey=Space -> paused\nmatched Space: 1\ninline Escape: escape pressed\n1\n",
    );
}

// ---------------------------------------------------------------------------
// 8. Triggering `change` and `submit` events
// ---------------------------------------------------------------------------

#[test]
fn change_and_submit_events_deliver_typed_values() {
    assert_stdout(
        "change_and_submit_events",
        "struct Slider { name: string }
        struct Checkbox { name: string }
        struct Form { name: string }

        set volume_slider = Slider { name = \"master\" }
        set mute_toggle = Checkbox { name = \"mute\" }
        set search_form = Form { name = \"search\" }

        event change(volume_slider) {
            aout(\"volume=\", A, event.number, \" label=\", A, event.value)
        }

        event change(mute_toggle) {
            aout(\"muted=\", A, event.checked)
        }

        event submit(search_form) {
            aout(\"submitted query=\", A, event.value)
        }

        block main(1) {
            set v = @event_new(\"change\", volume_slider)
            @event_set_number(v, 0.75)
            @event_set_value(v, \"75%\")
            @event_dispatch(v)

            set m = @event_set_checked(@event_new(\"change\", mute_toggle), on)
            @event_dispatch(m)

            set s = @event_set_value(@event_new(\"submit\", search_form), \"ascension os\")
            @event_dispatch(s)
        }",
        "volume=0.75 label=75%\nmuted=on\nsubmitted query=ascension os\n",
    );
}

// ---------------------------------------------------------------------------
// 9. Triggering `close` and `resize` events + event loop lifecycle
// ---------------------------------------------------------------------------

#[test]
fn close_and_resize_events_integrate_with_event_loop() {
    assert_stdout(
        "close_resize_event_loop",
        "struct Window { title: string }
        set window = Window { title = \"Studio\" }

        event resize(window) {
            aout(\"resized \", A, event.target, \" to \", A, event.width, \"x\", A, event.height)
        }

        event close(window) {
            aout(\"closing \", A, window.title)
            @event_quit()
        }

        event key(\"Space\") {
            aout(\"key Space\")
        }

        block main(1) {
            @event_post(@event_set_size(@event_new(\"resize\", window), 1280, 720))
            @event_post(@event_new(\"key\", \"Space\"))
            @event_post(@event_new(\"close\", window))
            // Posted after close: @event_quit() stops @event_loop() before this runs.
            @event_post(@event_set_size(@event_new(\"resize\", window), 1920, 1080))
            aout(\"pending before loop: \", A, @event_pending())
            set ran = @event_loop()
            aout(\"processed=\", A, ran, \" quit=\", A, @event_should_quit(), \" remaining=\", A, @event_pending())
        }",
        "pending before loop: 4\nresized window to 1280x720\nkey Space\nclosing Studio\nprocessed=3 quit=on remaining=1\n",
    );
}

// ---------------------------------------------------------------------------
// 10 & 11. Multiple handlers in declaration order & target selectivity
// ---------------------------------------------------------------------------

#[test]
fn multiple_handlers_for_same_event_and_target_execute_in_declaration_order() {
    assert_stdout(
        "multiple_handlers_declaration_order",
        "set play_button = \"play_button\"

        event press(play_button) {
            aout(\"handler 1\")
        }

        event press(play_button) {
            aout(\"handler 2\")
        }

        event press(play_button) {
            aout(\"handler 3\")
        }

        block main(1) {
            set count = @event_emit(\"press\", play_button)
            aout(\"matched=\", A, count)
        }",
        "handler 1\nhandler 2\nhandler 3\nmatched=3\n",
    );
}

#[test]
fn handlers_for_distinct_targets_and_types_match_selectively() {
    assert_stdout(
        "target_selectivity",
        "enum Control {
            play
            stop
            record
        }

        struct Panel {
            primary_id: int
            secondary_id: int
        }

        set panel = Panel { primary_id = 10, secondary_id = 20 }
        setc dynamic_target = \"alpha\"

        event press(Control.play) { aout(\"enum:play\") }
        event press(Control.stop) { aout(\"enum:stop\") }
        event release(Control.play) { aout(\"enum:play:release\") }
        event click(panel.primary_id) { aout(\"id:10\") }
        event click(panel.secondary_id) { aout(\"id:20\") }
        event press(dynamic_target) { aout(\"dyn:\", A, event.target) }

        block main(1) {
            @event_emit(\"press\", Control.play)
            @event_emit(\"click\", 20)
            @event_emit(\"press\", \"alpha\")
            dynamic_target = \"beta\"
            @event_emit(\"press\", \"alpha\")
            @event_emit(\"press\", \"beta\")
        }",
        "enum:play\nid:20\ndyn:alpha\ndyn:beta\n",
    );
}

// ---------------------------------------------------------------------------
// 12. Accessing event data, passing `event` to reuses, and `make.gui` widgets
// ---------------------------------------------------------------------------

#[test]
fn event_data_fields_work_in_expressions_reuses_and_foundation_gui_widgets() {
    assert_stdout(
        "event_data_and_make_gui_integration",
        "import make.gui

        set win = make.gui.screen(\"Player\")
        set play_button = make.gui.button(win, \"play\", \"Play\")
        set volume_slider = make.gui.slider(win, \"vol\", \"Volume\", 50.0, 100.0)

        reuse describe_event(e: event) -> string {
            when e.type == \"resize\" {
                return \"window_resize\"
            }
            return e.kind
        }

        event press(play_button) {
            set summary = describe_event(event)
            set valid_ts = event.timestamp >= 0
            aout(\"summary=\", A, summary, \" btn_idx=\", A, play_button, \" ts_ok=\", A, valid_ts)
            aout(\"printed=\", A, event)
        }

        event change(volume_slider) {
            make.gui.set_number(win, \"vol\", event.number)
            aout(\"slider_val=\", A, make.gui.number_of(win, \"vol\"))
        }

        event resize(win) {
            aout(\"kind=\", A, describe_event(event), \" title=\", A, win.title, \" size=\", A, event.width, \"x\", A, event.height)
        }

        block main(1) {
            @event_emit(\"press\", play_button)
            @event_dispatch(@event_set_number(@event_new(\"change\", volume_slider), 82.5))
            @event_dispatch(@event_set_size(@event_new(\"resize\", win), 1024, 768))
        }",
        "summary=press btn_idx=1 ts_ok=on\nprinted=event(press, target=play_button)\nslider_val=82.5\nkind=window_resize title=Player size=1024x768\n",
    );
}

// ---------------------------------------------------------------------------
// 13, 14, 15, 16. Coexistence with numbered, parallel, and unnumbered blocks
// ---------------------------------------------------------------------------

#[test]
fn numbered_blocks_preserve_queue_order_with_events_present() {
    assert_stdout(
        "numbered_blocks_with_events",
        "set trigger = \"go\"

        block third(30) {
            aout(\"queue 30\")
        }

        event press(trigger) {
            aout(\"event triggered inside queue 20\")
        }

        block first(10) {
            aout(\"queue 10\")
        }

        event key(\"Space\") {
            aout(\"never triggered\")
        }

        block second(20) {
            aout(\"queue 20 before\")
            @event_emit(\"press\", trigger)
            aout(\"queue 20 after\")
        }",
        "queue 10\nqueue 20 before\nevent triggered inside queue 20\nqueue 20 after\nqueue 30\n",
    );
}

#[test]
fn parallel_block_groups_and_barriers_remain_deterministic_with_events() {
    assert_stdout(
        "parallel_blocks_with_events",
        "set btn = \"sync_btn\"

        event click(btn) {
            aout(\"click handler executed\")
        }

        block before(1) {
            aout(\"before parallel\")
        }

        block worker_a(2:2x3) {
            aout(\"worker a\")
        }

        block worker_b(2:2x3) {
            aout(\"worker b\")
        }

        block worker_c(2:2x3) {
            aout(\"worker c\")
        }

        block after(3) {
            @event_emit(\"click\", btn)
            aout(\"after barrier\")
        }",
        "before parallel\nworker a\nworker b\nworker c\nclick handler executed\nafter barrier\n",
    );
}

#[test]
fn unnumbered_blocks_execute_in_declaration_order_after_numbered_queues() {
    assert_stdout(
        "unnumbered_blocks_order",
        "reuse seed() -> int {
            return 7
        }

        set btn = \"action\"

        event press(btn) {
            aout(\"event press action\")
        }

        block unnumbered_first() {
            aout(\"unnumbered 1\")
            @event_emit(\"press\", btn)
        }

        block numbered_late(20) {
            aout(\"numbered 20\")
        }

        block unnumbered_second(seed as s) {
            aout(\"unnumbered 2 seed=\", A, s)
        }

        block numbered_early(5) {
            aout(\"numbered 5\")
        }

        block unnumbered_third() {
            aout(\"unnumbered 3\")
        }",
        "numbered 5\nnumbered 20\nunnumbered 1\nevent press action\nunnumbered 2 seed=7\nunnumbered 3\n",
    );
}

// ---------------------------------------------------------------------------
// 17. Handler error isolation, runtime diagnostics, and re-entrancy safety
// ---------------------------------------------------------------------------

#[test]
fn handler_errors_are_isolated_and_do_not_disable_subsequent_handlers() {
    let run = match run_program(
        "handler_error_isolation",
        "set btn = \"fire\"
        set other = \"safe\"

        event press(btn) {
            aout(\"h1 before error\")
            fail \"boom in h1\"
            aout(\"h1 unreachable\")
        }

        event press(btn) {
            aout(\"h2 still runs after h1 failed\")
        }

        event press(other) {
            set z = 0
            aout(\"about to divide: \", A, 10 / z)
        }

        event press(other) {
            aout(\"other second handler runs cleanly\")
        }

        block main(1) {
            @event_emit(\"press\", btn)
            aout(\"errors after btn=\", A, @event_error_count(), \" last=\", A, @event_last_error())
            @event_emit(\"press\", other)
            aout(\"errors after other=\", A, @event_error_count(), \" last=\", A, @event_last_error())
        }",
    ) {
        Some(r) => r,
        None => return,
    };

    assert_eq!(
        run.status, 0,
        "runtime must survive isolated handler errors: {}",
        run.stderr
    );
    assert_eq!(
        run.stdout,
        "h1 before error\nh2 still runs after h1 failed\nerrors after btn=1 last=boom in h1\nabout to divide: other second handler runs cleanly\nerrors after other=2 last=division by zero\n"
    );
    assert!(
        run.stderr.contains("error: [event press(btn)] boom in h1"),
        "expected structured handler error in stderr, got:\n{}",
        run.stderr
    );
    assert!(
        run.stderr
            .contains("error: [event press(other)] division by zero"),
        "expected division-by-zero handler error in stderr, got:\n{}",
        run.stderr
    );
}

#[test]
fn reentrant_dispatch_is_deferred_in_fifo_order_and_bounded_against_cycles() {
    // Part 1: Re-entrant dispatch finishes all handlers of the active event
    // in declaration order before running the newly dispatched event.
    assert_stdout(
        "reentrant_fifo_order",
        "set first_btn = \"first\"
        set second_btn = \"second\"

        event press(first_btn) {
            aout(\"first:h1 start\")
            @event_emit(\"press\", second_btn)
            aout(\"first:h1 end\")
        }

        event press(first_btn) {
            aout(\"first:h2\")
        }

        event press(second_btn) {
            aout(\"second:h1\")
        }

        block main(1) {
            @event_emit(\"press\", first_btn)
        }",
        "first:h1 start\nfirst:h1 end\nfirst:h2\nsecond:h1\n",
    );

    // Part 2: Self-re-entrant infinite cycle is bounded cleanly without stack
    // overflow or process hang.
    let cycle = match run_program(
        "reentrant_cycle_bounded",
        "set loop_btn = \"cycle\"
        setc count = 0

        event press(loop_btn) {
            count = count + 1
            @event_emit(\"press\", loop_btn)
        }

        block main(1) {
            @event_emit(\"press\", loop_btn)
            aout(\"ran=\", A, count, \" errors=\", A, @event_error_count())
        }",
    ) {
        Some(r) => r,
        None => return,
    };

    assert_eq!(
        cycle.status, 0,
        "cycle guard should recover cleanly: {}",
        cycle.stderr
    );
    assert_eq!(cycle.stdout, "ran=1025 errors=1\n");
    assert!(
        cycle
            .stderr
            .contains("maximum re-entrant event dispatch depth (1024) exceeded"),
        "expected cycle diagnostic on stderr, got:\n{}",
        cycle.stderr
    );
}

#[test]
fn dynamic_unsupported_runtime_event_type_reports_error_cleanly() {
    let run = match run_program(
        "dynamic_bad_event_kind",
        "setc dynamic_kind = \"unknown_kind\"
        event key(\"Space\") { aout(\"space\") }
        block main(1) {
            set ev = @event_new(dynamic_kind, \"Space\")
            set matched = @event_dispatch(ev)
            aout(\"matched=\", A, matched, \" errs=\", A, @event_error_count())
            @event_emit(\"key\", \"Space\")
        }",
    ) {
        Some(r) => r,
        None => return,
    };

    assert_eq!(run.status, 0);
    assert_eq!(run.stdout, "matched=0 errs=1\nspace\n");
    assert!(
        run.stderr
            .contains("unsupported runtime event type 'unknown_kind'"),
        "got stderr:\n{}",
        run.stderr
    );
}

#[test]
fn imported_module_events_and_local_event_identifier_compatibility_work() {
    let run = match run_files(
        "module_events_and_local_ident",
        &[
            (
                "shortcuts.ma",
                "module shortcuts\nevent key(\"Space\") {\n    aout(\"module key handler\")\n}\n",
            ),
            (
                "main.ma",
                "import shortcuts\nevent key(\"Space\") {\n    aout(\"root key handler\")\n}\nblock main(1) {\n    @event_emit(\"key\", \"Space\")\n    setc event = 41\n    event = event + 1\n    aout(\"local var event=\", A, event)\n}\n",
            ),
        ],
        "main.ma",
    ) {
        Some(r) => r,
        None => return,
    };
    assert_eq!(run.status, 0, "stderr: {}", run.stderr);
    assert_eq!(
        run.stdout,
        "module key handler\nroot key handler\nlocal var event=42\n"
    );
}

#[test]
fn event_step_and_reset_manage_queue_and_error_state() {
    assert_stdout(
        "event_step_and_reset",
        "set btn = \"step_btn\"

        event press(btn) {
            aout(\"stepped \", A, event.value)
        }

        block main(1) {
            @event_post(@event_set_value(@event_new(\"press\", btn), \"one\"))
            @event_post(@event_set_value(@event_new(\"press\", btn), \"two\"))
            aout(\"pending=\", A, @event_pending())
            set s1 = @event_step()
            aout(\"step1=\", A, s1)
            aout(\"pending=\", A, @event_pending())
            @event_reset()
            aout(\"after_reset_pending=\", A, @event_pending(), \" step_empty=\", A, @event_step())
        }",
        "pending=2\nstepped one\nstep1=on\npending=1\nafter_reset_pending=0 step_empty=off\n",
    );
}

#[test]
fn dynamic_target_evaluation_error_is_isolated_from_healthy_handlers() {
    let run = match run_program(
        "target_eval_error_isolated",
        "set ids = [\"ok\"]
        setc bad_index = 5

        event press(ids[bad_index]) {
            aout(\"unreachable bad target handler\")
        }

        event press(ids[1]) {
            aout(\"healthy target handler ran\")
        }

        block main(1) {
            @event_emit(\"press\", \"ok\")
            aout(\"errs=\", A, @event_error_count())
        }",
    ) {
        Some(r) => r,
        None => return,
    };
    assert_eq!(run.status, 0, "stderr: {}", run.stderr);
    assert_eq!(run.stdout, "healthy target handler ran\nerrs=1\n");
    assert!(
        run.stderr.contains("array index out of bounds"),
        "expected bounds error in stderr, got:\n{}",
        run.stderr
    );
}

#[test]
fn optimizer_preserves_event_handler_behaviour() {
    let src = "set btn = \"opt_btn\"
        event press(btn) {
            set scale = 2 + 3 * 4
            set moved = (event.x + 0) * 1 + scale
            when 1 < 2 {
                aout(\"moved=\", A, moved)
            } anyelse {
                aout(\"dead\")
            }
        }
        block main() {
            set ev = @event_set_pointer(@event_new(\"press\", btn), 10, 20, 1)
            @event_dispatch(ev)
        }";
    let opt = run_program_opts("event_opt", src, minus_a::Options { optimize: true });
    let plain = run_program_opts("event_noopt", src, minus_a::Options { optimize: false });
    if let (Some(a), Some(b)) = (opt, plain) {
        assert_eq!(a.stdout, "moved=24\n");
        assert_eq!(a.stdout, b.stdout);
        assert_eq!(a.status, b.status);
    }
}
