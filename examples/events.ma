// First-class `event` declarations and the runtime event loop.
//
// Declaring an `event` registers a handler without executing its body.
// Normal `block` queues run on schedule, and event handlers run in
// declaration order only when matching events are dispatched.

struct Control {
    id: string
    label: string
}

set window = Control { id = "studio_window", label = "Studio" }
set play_button = Control { id = "play_button", label = "Play" }
set volume_slider = Control { id = "volume_slider", label = "Volume" }
set search_box = Control { id = "search_box", label = "Search" }

setc playing = off
setc volume = 0.50

event press(play_button) {
    aout("press ", A, event.target, " at (", A, event.x, ", ", A, event.y, ")")
}

event release(play_button) {
    aout("release ", A, event.target)
}

event click(play_button) {
    playing = on
    aout("click ", A, play_button.label, " -> playing=", A, playing)
}

// A second handler on the same event type and target runs after the first,
// strictly following source declaration order.
event click(play_button) {
    aout("status indicator updated")
}

event key("Space") {
    when playing {
        playing = off
    } anyelse {
        playing = on
    }
    aout("key ", A, event.key, " toggled playing=", A, playing)
}

event change(volume_slider) {
    volume = event.number
    aout("volume changed to ", A, volume)
}

event submit(search_box) {
    aout("search submitted: ", A, event.value)
}

event resize(window) {
    aout("window resized to ", A, event.width, "x", A, event.height)
}

event close(window) {
    aout("closing ", A, window.label)
    @event_quit()
}

block setup(1) {
    aout("registered handlers: ", A, @event_handler_count())
    @event_post(@event_set_size(@event_new("resize", window), 1280, 720))
    @event_post(@event_set_pointer(@event_new("press", play_button), 48, 24, 1))
    @event_post(@event_new("release", play_button))
    @event_post(@event_new("click", play_button))
    @event_post(@event_set_number(@event_new("change", volume_slider), 0.85))
    @event_post(@event_set_value(@event_new("submit", search_box), "ambient synth"))
    @event_post(@event_new("key", "Space"))
    @event_post(@event_new("close", window))
}

block run_events(2) {
    set processed = @event_loop()
    aout("dispatched ", A, processed, " events")
}
