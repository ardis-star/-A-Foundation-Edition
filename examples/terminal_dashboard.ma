// A terminal interface built with make.gui, plus a PNG snapshot of the same
// widget tree so the layout can be inspected without a terminal.
import make.file
import make.graphics
import make.gui

block main(1) {
    setc ui = make.gui.screen("Deploy dashboard")
    make.gui.panel(ui, "service", "Service")
    make.gui.label(ui, "hint", "Adjust the release and press Save")
    make.gui.text_input(ui, "service_name", "name")
    make.gui.set_value(ui, "service_name", "checkout-api")
    make.gui.checkbox(ui, "canary", "Canary first", on)
    make.gui.toggle(ui, "autoscale", "Autoscaling", off)
    make.gui.slider(ui, "replicas", "Replicas", 3.0, 12.0)
    make.gui.dropdown(ui, "region", "Region", "eu-central|eu-west|us-east")
    make.gui.list_box(ui, "versions", "v2.2.9|v2.3.0|v2.3.1")
    make.gui.tabs(ui, "tabs", "Overview|Logs|Metrics")
    make.gui.button(ui, "save", "Save")
    make.gui.notify(ui, "saved", "Draft kept locally", 3.0)

    aout("widgets: ", A, ui.count)
    aout("service: ", A, make.gui.value_of(ui, "service_name"))
    aout("canary: ", A, make.gui.checked(ui, "canary"))
    make.gui.set_number(ui, "replicas", 8.0)
    aout("replicas: ", A, make.gui.number_of(ui, "replicas"))
    aout("save is widget ", A, make.gui.index_of(ui, "save"),
         " of kind ", A, make.gui.kind_of(ui, make.gui.index_of(ui, "save")))

    // Three frames of the real terminal renderer: layout, colours, status bar.
    set last = make.gui.run(ui, 3, 10)
    aout("last activation: '", A, last, "'")

    setc shot = make.gui.snapshot(ui, 360, 320)
    set saved = make.graphics.save_png(shot, "dashboard.png")
    aout("snapshot written: ", A, saved, " (", A, @file_size("dashboard.png"), " bytes)")
    set removed = make.file.delete("dashboard.png")
    aout("cleaned up: ", A, removed)
}
