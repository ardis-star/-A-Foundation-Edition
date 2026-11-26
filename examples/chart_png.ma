// Chart to PNG: make.graphics for the drawing, make.image to write the file.
import make.file
import make.graphics
import make.image
import make.string

block main(1) {
    set labels = make.string.split("mon|tue|wed|thu|fri", "|")
    set values = [12, 31, 25, 47, 33]

    setc chart = make.graphics.canvas(320, 220, make.graphics.background(20, 22, 30))
    make.graphics.text(chart, 10.0, 8.0, "Weekly requests", make.graphics.fill_color(240, 240, 250), 1)
    make.graphics.linear_gradient(chart, 0.0, 200.0, 0.0, 219.0,
        make.graphics.fill_color(40, 60, 120), make.graphics.fill_color(20, 22, 30), on)

    setc i = 1
    loop {
        while i <= values.length {
            set height = 50.0 + @to_double(values[i]) * 1.9
            set left = 20.0 + @to_double(i - 1) * 58.0
            setc color = make.image.rgb(90, 170, 255)
            when i % 2 == 0 { color = make.image.rgb(255, 150, 60) }
            make.graphics.rectangle(chart, left, 190.0 - height, 42.0, height,
                make.graphics.fill_color_alpha(make.image.red_of(color), make.image.green_of(color), make.image.blue_of(color), 230))
            make.graphics.text(chart, left + 4.0, 194.0, labels[i], make.graphics.fill_color(200, 205, 220), 1)
            make.graphics.text(chart, left + 4.0, 178.0 - height, @str_from_int(values[i]),
                make.graphics.fill_color(255, 255, 255), 1)
            i = i + 1
        }
    }

    make.graphics.line(chart, 10.0, 189.0, 310.0, 189.0, make.graphics.fill_color(120, 130, 150), 1)
    make.graphics.rounded_rectangle(chart, 4.0, 2.0, 312.0, 216.0, 8.0, make.graphics.fill_color_alpha(255, 255, 255, 30))

    set saved = make.graphics.save_png(chart, "chart.png")
    aout("chart written: ", A, saved, " (", A, @file_size("chart.png"), " bytes)")
    aout("canvas is ", A, make.graphics.width_of(chart), "x", A, make.graphics.height_of(chart))

    setc pixels = make.graphics.to_image(chart)
    aout("image ", A, make.image.describe(pixels))
    aout("sample pixel (60, 150) is ", A, make.image.to_hex(make.image.get_pixel(pixels, 60, 150)))
    set removed = make.file.delete("chart.png")
    aout("cleaned up: ", A, removed)
}
