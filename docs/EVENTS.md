# Events and the runtime event loop

In -A, scheduled work lives in `block` declarations and reactive work lives in
`event` declarations. An `event` declaration binds a handler body to a specific
event type and target without placing that body into any execution queue.

```
struct Control {
    id: string
    label: string
}

set play_button = Control { id = "play", label = "Play" }
set volume_slider = Control { id = "volume", label = "Volume" }
set window = Control { id = "main", label = "Studio" }

event press(play_button) {
    aout("pressed ", A, play_button.label, " at (", A, event.x, ", ", A, event.y, ")")
}

event key("Space") {
    aout("key: ", A, event.key)
}

event change(volume_slider) {
    aout("volume: ", A, event.number)
}

event resize(window) {
    aout("size: ", A, event.width, "x", A, event.height)
}
```

## Syntax

```
event := "event" EVENT_TYPE "(" target_expr ")" "{" stmt* "}"
```

`event` declarations appear at top level alongside `block`, `reuse`, `struct`,
`enum`, `trait` and `impl`. Event handlers are registered automatically and may
not be marked `pub` or nested inside a `block` or `reuse`.

## Supported event types

| Event type | Typical meaning | Target rule |
| --- | --- | --- |
| `press` | pointer, touch or button press | widget/window object, string id, int handle, enum or pointer |
| `release` | pointer, touch or button release | widget/window object, string id, int handle, enum or pointer |
| `click` | completed click or activation | widget/window object, string id, int handle, enum or pointer |
| `key` | keyboard key trigger | non-empty `string` naming the key (e.g. `"Space"`, `"Escape"`) |
| `change` | value, number or toggle state change | widget/control object, string id, int handle, enum or pointer |
| `submit` | form or text-input submission | widget/form object, string id, int handle, enum or pointer |
| `close` | window or dialog close request | window/dialog object, string id, int handle, enum or pointer |
| `resize` | window or surface dimension change | window/surface object, string id, int handle, enum or pointer |

Unknown event names (for example `event hover(btn) { ... }`) are rejected at
compile time with `E_PARSE`.

## Event targets

The expression inside `event <type>(<target>)` identifies what the handler
listens to:

* **Widget, window or struct reference** — `event press(play_button)`,
  `event resize(window)`. Matched by value/object identity.
* **String identifier or key name** — `event key("Space")`,
  `event click("save_btn")`. Matched by string content; empty literal strings
  are rejected at compile time.
* **Integer handle or widget index** — `event press(play_id)` (including widget
  handles returned by `make.gui` constructors). Matched by integer equality.
* **Enum variant or pointer** — `event press(Action.play)`, `event click(ptr)`.
  Matched by variant or address identity.

Variable and field targets (`play_button`, `panel.primary_id`) are resolved
through the normal scope and module rules and evaluated dynamically when
matching, so reassigning a `setc` target variable updates what the handler
matches. Undefined target names, reuse/type names used as targets, and invalid
target types (`bool`, `double`, arrays, results) are rejected at compile time.

## Registration and how `event` differs from `block`

| Aspect | `block` | `event` |
| --- | --- | --- |
| Role | scheduled unit of execution | reactive handler for a specific event and target |
| Startup behavior | queued and executed automatically by the scheduler | registered automatically in the runtime handler table; body does **not** run at startup |
| Ordering | numbered queues `(N)`, parallel groups `(N:N)` / `(N:NxK)`, then unnumbered `()` blocks in declaration order | never enters any block queue; matching handlers run in source declaration order when dispatched |
| Return values | none (`return` invalid) | none (`return` invalid) |
| Failure behavior | `fail` or runtime check aborts the program with exit status 1 | errors are isolated per handler invocation, reported to `stderr`, and do not abort the runtime or disable other handlers |

Declaring an `event` never executes its body unless a matching event is
dispatched. A program may contain both `block` and `event` declarations in any
order, or only `event` declarations.

## Event data access

Inside every `event` body, the read-only binding `event` (of type `event`)
provides the dispatched event's metadata and payload:

| Field | Type | Description |
| --- | --- | --- |
| `event.type` / `event.kind` | `string` | canonical event type (`"press"`, `"key"`, `"resize"`, …) |
| `event.target` | `string` | target identifier or label |
| `event.key` | `string` | key name for `key` events (e.g. `"Space"`) |
| `event.x`, `event.y` | `int` | pointer coordinates (`0` when unset) |
| `event.button` | `int` | pointer button index (`0` when unset) |
| `event.value` | `string` | text payload for `change` / `submit` (`""` when unset) |
| `event.number` | `double` | numeric payload for sliders / `change` (`0.0` when unset) |
| `event.checked` | `bool` | boolean state for toggles / checkboxes (`off` when unset) |
| `event.width`, `event.height` | `int` | dimensions for `resize` (`0` when unset) |
| `event.timestamp` | `int` | monotonic timestamp in milliseconds when created |

`event` values can also be passed to `reuse` functions (`reuse inspect(e: event)`).
Referencing `event` outside an event handler (unless a local or global variable
named `event` is in scope), accessing unknown fields, or assigning to `event` or
its fields is a compile error.

## Dispatch, declaration order and the runtime event loop

Events can be created and dispatched directly or driven through the runtime FIFO
event queue — the backend-independent mechanism designed for window, GUI and
application event sources:

* `@event_emit(kind, target) -> int` — create and immediately dispatch an event,
  returning how many handlers matched.
* `@event_new(kind, target) -> event` — construct an `event` object whose
  payload can be populated with `@event_set_pointer`, `@event_set_key`,
  `@event_set_value`, `@event_set_number`, `@event_set_checked` and
  `@event_set_size` (each returns the same `event` for chaining).
* `@event_dispatch(ev) -> int` — synchronously dispatch `ev` to every matching
  handler in declaration order (imported modules first, then the root module).
* `@event_post(ev)` — enqueue `ev` onto the runtime event queue without
  dispatching it immediately.
* `@event_step() -> bool` — pop and dispatch at most one queued event (`on` when
  an event was processed, `off` when the queue was empty).
* `@event_loop() -> int` — drain and dispatch queued events in FIFO order until
  the queue is empty or `@event_quit()` is called, returning the number of
  dispatched events.
* `@event_quit()` / `@event_should_quit() -> bool` — request clean termination
  of `@event_loop()` (typically from `event close(window)`).
* `@event_pending() -> int`, `@event_handler_count() -> int`, `@event_reset()`.

### Re-entrancy protection

If a running handler dispatches another event on the same thread via
`@event_emit` or `@event_dispatch`, the runtime does **not** recurse on the call
stack. Instead, all remaining handlers for the active event finish first in
declaration order, and the newly dispatched event runs immediately afterwards in
FIFO order. Self-triggering cycles are bounded at 1024 deferred dispatches (and
65536 steps in `@event_loop()`), reporting a clear runtime error rather than
overflowing the stack or hanging.

## Error handling inside handlers

Errors inside an `event` body (`fail "..."`, division by zero, array bounds
checks) are isolated to the failing handler invocation:

1. the runtime writes `error: [event <kind>(<target>)] <reason>` to `stderr`;
2. `@event_error_count()` is incremented and `@event_last_error()` records the
   message;
3. any remaining matching handlers for the same event, and subsequent events in
   the event loop, continue to execute normally.

See [`examples/events.ma`](../examples/events.ma) for a complete runnable
program exercising all eight event types and the event loop.
