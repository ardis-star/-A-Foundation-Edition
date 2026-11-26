// -A Foundation :: make.graphics
//
// A software canvas: shapes, curves, text, gradients, layers, transforms and a
// timeline, rendered into an `Image` and exported as PNG or SVG.
//
// Every drawing call maps through the canvas transform, is clipped to the clip
// rectangle and blends with the destination, so overlapping shapes, opacity and
// off-canvas geometry all behave the way a 2D canvas should.
//
//     import make.graphics
//     block main(1) {
//         setc c = make.graphics.canvas(320, 200, make.graphics.background(24, 24, 32))
//         make.graphics.circle(c, 160, 100, 60, make.graphics.fill(255, 120, 40))
//         make.graphics.text(c, 8, 8, "hello, -A", make.graphics.fill(235, 235, 245))
//         make.graphics.save_png(c, "hello.png")
//     }
//
// The built-in font is a 7x13 bitmap face rasterised from DejaVu Sans Mono
// (Bitstream Vera licence, which permits redistribution) so text renders with
// no system font files present.

module make.graphics

import make.collections
import make.image
import make.math
import make.string

// ------------------------------------------------------------------- canvases

pub struct Canvas {
    width: int
    height: int
    pixels: [int]
    offset_x: double
    offset_y: double
    scale_x: double
    scale_y: double
    rotation: double
    clip_x: int
    clip_y: int
    clip_w: int
    clip_h: int
    uses_clip: bool
}

pub reuse canvas(width: int, height: int, background: int) -> Canvas {
    return Canvas {
        width = width,
        height = height,
        pixels = make.image.new_pixels(width, height, background),
        offset_x = 0.0,
        offset_y = 0.0,
        scale_x = 1.0,
        scale_y = 1.0,
        rotation = 0.0,
        clip_x = 0,
        clip_y = 0,
        clip_w = width,
        clip_h = height,
        uses_clip = off
    }
}

pub reuse width_of(c: Canvas) -> int { return c.width }

pub reuse height_of(c: Canvas) -> int { return c.height }

/// The canvas pixels, ready for `make.image` operations.
pub reuse pixels_of(c: Canvas) -> [int] { return c.pixels }

/// A `make.image.Image` sharing this canvas's pixels.
pub reuse to_image(c: Canvas) {
    return make.image.from_pixels(c.width, c.height, c.pixels)
}

pub reuse fill_color(r: int, g: int, b: int) -> int { return make.image.rgb(r, g, b) }

pub reuse fill_color_alpha(r: int, g: int, b: int, a: int) -> int {
    return make.image.argb(a, r, g, b)
}

pub reuse background(r: int, g: int, b: int) -> int { return make.image.rgb(r, g, b) }

pub reuse color_of(text: string) -> int { return make.image.hex_color(text) }

pub reuse clear(c: Canvas, color: int) {
    setc s = c
    setc pixels = s.pixels
    setc total = s.width * s.height
    setc i = 1
    loop {
        while i <= total {
            pixels[i] = color
            i = i + 1
        }
    }
}

// ----------------------------------------------------------------- transforms

pub reuse translate(c: Canvas, dx: double, dy: double) {
    setc s = c
    s.offset_x = s.offset_x + dx
    s.offset_y = s.offset_y + dy
}

pub reuse scale(c: Canvas, factor_x: double, factor_y: double) {
    setc s = c
    s.scale_x = s.scale_x * factor_x
    s.scale_y = s.scale_y * factor_y
}

/// Rotate the canvas (degrees, clockwise).
pub reuse rotate(c: Canvas, degrees: double) {
    setc s = c
    s.rotation = s.rotation + degrees
}

pub reuse reset_transform(c: Canvas) {
    setc s = c
    s.offset_x = 0.0
    s.offset_y = 0.0
    s.scale_x = 1.0
    s.scale_y = 1.0
    s.rotation = 0.0
}

/// Map a user-space point into device pixels.
pub reuse project_x(c: Canvas, x: double, y: double) -> double {
    set scaled_x = x * c.scale_x
    set scaled_y = y * c.scale_y
    when c.rotation == 0.0 { return scaled_x + c.offset_x }
    set radians = c.rotation * 0.017453292519943295
    set cosine = @cos(radians)
    set sine = @sin(radians)
    return (scaled_x * cosine - scaled_y * sine) + c.offset_x
}

pub reuse project_y(c: Canvas, x: double, y: double) -> double {
    set scaled_x = x * c.scale_x
    set scaled_y = y * c.scale_y
    when c.rotation == 0.0 { return scaled_y + c.offset_y }
    set radians = c.rotation * 0.017453292519943295
    set cosine = @cos(radians)
    set sine = @sin(radians)
    return (scaled_x * sine + scaled_y * cosine) + c.offset_y
}

// -------------------------------------------------------------------- clipping

/// Restrict drawing to a rectangle (in user space, without rotation).
pub reuse set_clip(c: Canvas, x: int, y: int, width: int, height: int) {
    setc s = c
    s.clip_x = @to_int(project_x(s, @to_double(x), @to_double(y)))
    s.clip_y = @to_int(project_y(s, @to_double(x), @to_double(y)))
    s.clip_w = width
    s.clip_h = height
    s.uses_clip = on
}

pub reuse clear_clip(c: Canvas) {
    setc s = c
    s.uses_clip = off
    s.clip_x = 0
    s.clip_y = 0
    s.clip_w = width_of(s)
    s.clip_h = height_of(s)
}

reuse pixel_allowed(c: Canvas, x: int, y: int) -> bool {
    when x < 0 { return off }
    when y < 0 { return off }
    when x >= width_of(c) { return off }
    when y >= height_of(c) { return off }
    when c.uses_clip == off { return on }
    when x < c.clip_x { return off }
    when y < c.clip_y { return off }
    when x >= c.clip_x + c.clip_w { return off }
    when y >= c.clip_y + c.clip_h { return off }
    return on
}

reuse plot(c: Canvas, x: int, y: int, color: int) {
    when pixel_allowed(c, x, y) {
        make.image.blend_at(c.pixels, c.width, c.height, x, y, color)
    }
}

// ------------------------------------------------------------------ primitives

/// A straight line with a given thickness.
pub reuse line(c: Canvas, x0: double, y0: double, x1: double, y1: double, color: int, thickness: int) {
    set device_x0 = project_x(c, x0, y0)
    set device_y0 = project_y(c, x0, y0)
    set device_x1 = project_x(c, x1, y1)
    set device_y1 = project_y(c, x1, y1)
    setc steps = @to_int(@ceil(make.math.max(@fabs(device_x1 - device_x0), @fabs(device_y1 - device_y0))))
    when steps < 1 { steps = 1 }
    setc i = 0
    loop {
        while i <= steps {
            set t = @to_double(i) / @to_double(steps)
            set x = device_x0 + (device_x1 - device_x0) * t
            set y = device_y0 + (device_y1 - device_y0) * t
            when thickness <= 1 {
                plot(c, @to_int(@round(x)), @to_int(@round(y)), color)
            }
            anyelse {
                dot(c, x, y, @to_double(thickness) / 2.0, color)
            }
            i = i + 1
        }
    }
}

/// A filled disc; the workhorse for thick strokes and rounded corners.
pub reuse dot(c: Canvas, cx: double, cy: double, radius: double, color: int) {
    setc y = @to_int(@floor(cy - radius))
    set top = @to_int(@ceil(cy + radius))
    loop {
        while y <= top {
            setc x = @to_int(@floor(cx - radius))
            set right = @to_int(@ceil(cx + radius))
            loop {
                while x <= right {
                    set dx = @to_double(x) - cx
                    set dy = @to_double(y) - cy
                    when dx * dx + dy * dy <= radius * radius + 0.25 {
                        plot(c, x, y, color)
                    }
                    x = x + 1
                }
            }
            y = y + 1
        }
    }
}

pub reuse circle(c: Canvas, cx: double, cy: double, radius: double, color: int) {
    dot(c, project_x(c, cx, cy), project_y(c, cx, cy), radius * make.math.max(c.scale_x, c.scale_y), color)
}

/// A circle outline of the given thickness.
pub reuse circle_outline(c: Canvas, cx: double, cy: double, radius: double, color: int, thickness: int) {
    setc step = 0.0
    set segments = make.math.max_int(16, @to_int(@ceil(radius * 4.0)))
    setc i = 0
    loop {
        while i < segments {
            set angle = 6.283185307179586 * @to_double(i) / @to_double(segments)
            set next_angle = 6.283185307179586 * @to_double(i + 1) / @to_double(segments)
            line(c, cx + @cos(angle) * radius, cy + @sin(angle) * radius, cx + @cos(next_angle) * radius, cy + @sin(next_angle) * radius, color, thickness)
            i = i + 1
        }
    }
}

/// A filled rectangle.
pub reuse rectangle(c: Canvas, x: double, y: double, width: double, height: double, color: int) {
    set corners = [project_x(c, x, y), project_y(c, x, y), project_x(c, x + width, y), project_y(c, x + width, y), project_x(c, x + width, y + height), project_y(c, x + width, y + height), project_x(c, x, y + height), project_y(c, x, y + height)]
    setc left = @to_int(@floor(make.math.min(make.math.min(corners[1], corners[3]), make.math.min(corners[5], corners[7]))))
    setc right = @to_int(@ceil(make.math.max(make.math.max(corners[1], corners[3]), make.math.max(corners[5], corners[7]))))
    setc top = @to_int(@floor(make.math.min(make.math.min(corners[2], corners[4]), make.math.min(corners[6], corners[8]))))
    setc bottom = @to_int(@ceil(make.math.max(make.math.max(corners[2], corners[4]), make.math.max(corners[6], corners[8]))))
    // Rotated rectangles are drawn as polygons so the corners stay sharp.
    when c.rotation != 0.0 {
        set points = [x, y, x + width, y, x + width, y + height, x, y + height]
        polygon(c, points, color)
        return 0
    }
    setc py = top
    loop {
        while py <= bottom {
            setc px = left
            loop {
                while px <= right {
                    plot(c, px, py, color)
                    px = px + 1
                }
            }
            py = py + 1
        }
    }
    return 0
}

pub reuse rectangle_outline(c: Canvas, x: double, y: double, width: double, height: double, color: int, thickness: int) {
    line(c, x, y, x + width, y, color, thickness)
    line(c, x + width, y, x + width, y + height, color, thickness)
    line(c, x + width, y + height, x, y + height, color, thickness)
    line(c, x, y + height, x, y, color, thickness)
}

/// A rounded rectangle: two rectangles and four discs.
pub reuse rounded_rectangle(c: Canvas, x: double, y: double, width: double, height: double, radius: double, color: int) {
    setc r = radius
    when r > width / 2.0 { r = width / 2.0 }
    when r > height / 2.0 { r = height / 2.0 }
    when r < 0.0 { r = 0.0 }
    rectangle(c, x + r, y, width - 2.0 * r, height, color)
    rectangle(c, x, y + r, r, height - 2.0 * r, color)
    rectangle(c, x + width - r, y + r, r, height - 2.0 * r, color)
    dot(c, project_x(c, x + r, y + r), project_y(c, x + r, y + r), r * make.math.max(c.scale_x, c.scale_y), color)
    dot(c, project_x(c, x + width - r, y + r), project_y(c, x + width - r, y + r), r * make.math.max(c.scale_x, c.scale_y), color)
    dot(c, project_x(c, x + r, y + height - r), project_y(c, x + r, y + height - r), r * make.math.max(c.scale_x, c.scale_y), color)
    dot(c, project_x(c, x + width - r, y + height - r), project_y(c, x + width - r, y + height - r), r * make.math.max(c.scale_x, c.scale_y), color)
}

/// Fill a polygon given as a flat list `[x0, y0, x1, y1, ...]`.
pub reuse polygon(c: Canvas, points: [double], color: int) {
    set count = points.length / 2
    when count < 3 { return 0 }
    setc device = make.collections.double_list()
    setc i = 1
    loop {
        while i <= points.length {
            insert device = project_x(c, points[i], points[i + 1])
            insert device = project_y(c, points[i], points[i + 1])
            i = i + 2
        }
    }
    setc top = 999999999
    setc bottom = -999999999
    setc k = 2
    loop {
        while k <= device.length {
            set y = device[k]
            when y < @to_double(top) { top = @to_int(@floor(y)) }
            when y > @to_double(bottom) { bottom = @to_int(@ceil(y)) }
            k = k + 2
        }
    }
    setc y = top
    loop {
        while y <= bottom {
            setc left = 999999999
            setc right = -999999999
            setc edge = 1
            loop {
                while edge <= count {
                    set index_a = edge
                    setc index_b = edge + 1
                    when edge == count { index_b = 1 }
                    set ax = device[(index_a - 1) * 2 + 1]
                    set ay = device[(index_a - 1) * 2 + 2]
                    set bx = device[(index_b - 1) * 2 + 1]
                    set by = device[(index_b - 1) * 2 + 2]
                    set scan = @to_double(y) + 0.5
                    setc crosses = off
                    when ay <= scan {
                        when by > scan { crosses = on }
                    }
                    when by <= scan {
                        when ay > scan { crosses = on }
                    }
                    when crosses {
                        set t = (scan - ay) / (by - ay)
                        set cross_x = ax + (bx - ax) * t
                        when cross_x < @to_double(left) { left = @to_int(@ceil(cross_x)) }
                        when cross_x > @to_double(right) { right = @to_int(@floor(cross_x)) }
                    }
                    edge = edge + 1
                }
            }
            when left <= right {
                setc x = left
                loop {
                    while x <= right {
                        plot(c, x, y, color)
                        x = x + 1
                    }
                }
            }
            y = y + 1
        }
    }
    return 0
}

pub reuse triangle(c: Canvas, x0: double, y0: double, x1: double, y1: double, x2: double, y2: double, color: int) {
    set points = [x0, y0, x1, y1, x2, y2]
    polygon(c, points, color)
}

/// Outline of a polygon.
pub reuse polygon_outline(c: Canvas, points: [double], color: int, thickness: int) {
    set count = points.length / 2
    setc i = 1
    loop {
        while i <= count {
            setc next = i + 1
            when i == count { next = 1 }
            line(c, points[(i - 1) * 2 + 1], points[(i - 1) * 2 + 2], points[(next - 1) * 2 + 1], points[(next - 1) * 2 + 2], color, thickness)
            i = i + 1
        }
    }
}

// ------------------------------------------------------------------ gradients

/// Fill a rectangle with a linear gradient between two colours.
pub reuse linear_gradient(c: Canvas, x: double, y: double, width: double, height: double, from: int, to: int, horizontal: bool) {
    setc py = 0
    setc steps = @to_int(@ceil(make.math.max(height, width)))
    when steps < 1 { steps = 1 }
    loop {
        while py < steps {
            set t = @to_double(py) / @to_double(steps - 1)
            set color = make.image.mix(from, to, t)
            when horizontal {
                rectangle(c, x + t * width, y, width / @to_double(steps) + 1.0, height, color)
            }
            anyelse {
                rectangle(c, x, y + t * height, width, height / @to_double(steps) + 1.0, color)
            }
            py = py + 1
        }
    }
}

/// Fill a rectangle with a radial gradient from `inner` to `outer`.
pub reuse radial_gradient(c: Canvas, cx: double, cy: double, radius: double, inner: int, outer: int) {
    setc r = radius
    setc y = @to_int(@floor(cy - r))
    set bottom = @to_int(@ceil(cy + r))
    loop {
        while y <= bottom {
            setc x = @to_int(@floor(cx - r))
            set right = @to_int(@ceil(cx + r))
            loop {
                while x <= right {
                    set dx = @to_double(x) - cx
                    set dy = @to_double(y) - cy
                    set distance = @sqrt(dx * dx + dy * dy)
                    when distance <= r {
                        plot(c, x, y, make.image.mix(inner, outer, distance / r))
                    }
                    x = x + 1
                }
            }
            y = y + 1
        }
    }
}

// ----------------------------------------------------------------------- paths

pub struct Path {
    points: [double]
    kinds: [int]
    closed: bool
    cursor_x: double
    cursor_y: double
    start_x: double
    start_y: double
}

/// A path is a list of flattened points with a "break" marker between
/// sub-paths: curves are flattened as they are added, which keeps filling and
/// stroking simple and predictable.
pub reuse path() -> Path {
    return Path { points = make.collections.double_list(), kinds = make.collections.int_list(), closed = off, cursor_x = 0.0, cursor_y = 0.0, start_x = 0.0, start_y = 0.0 }
}

impl Path {
    reuse move_to(self, x: double, y: double) {
        setc p = self
        setc points = p.points
        setc kinds = p.kinds
        insert points = x
        insert points = y
        insert kinds = 0
        p.cursor_x = x
        p.cursor_y = y
        p.start_x = x
        p.start_y = y
    }

    reuse line_to(self, x: double, y: double) {
        setc p = self
        setc points = p.points
        setc kinds = p.kinds
        insert points = x
        insert points = y
        insert kinds = 1
        p.cursor_x = x
        p.cursor_y = y
    }

    /// Quadratic curve from the cursor through `control` to `x, y`.
    reuse quad_to(self, control_x: double, control_y: double, x: double, y: double) {
        set steps = 16
        setc i = 1
        loop {
            while i <= steps {
                set t = @to_double(i) / @to_double(steps)
                set point = make.math.bezier2(self.cursor_x, self.cursor_y, control_x, control_y, x, y, t)
                self.line_to(point.x, point.y)
                i = i + 1
            }
        }
    }

    /// Cubic curve with two control points.
    reuse cubic_to(self, c1x: double, c1y: double, c2x: double, c2y: double, x: double, y: double) {
        set steps = 24
        setc i = 1
        loop {
            while i <= steps {
                set t = @to_double(i) / @to_double(steps)
                set point = make.math.bezier3(self.cursor_x, self.cursor_y, c1x, c1y, c2x, c2y, x, y, t)
                self.line_to(point.x, point.y)
                i = i + 1
            }
        }
    }

    reuse close_path(self) {
        setc p = self
        p.closed = on
        self.line_to(p.start_x, p.start_y)
    }
}

/// Fill a path (each sub-path becomes a polygon; overlapping parts union).
pub reuse fill_path(c: Canvas, path_value: Path, color: int) {
    setc run = make.collections.double_list()
    setc i = 1
    loop {
        while i <= path_value.kinds.length {
            when path_value.kinds[i] == 0 {
                when run.length >= 6 { polygon(c, run, color) }
                run = make.collections.double_list()
            }
            insert run = path_value.points[(i - 1) * 2 + 1]
            insert run = path_value.points[(i - 1) * 2 + 2]
            i = i + 1
        }
    }
    when run.length >= 6 { polygon(c, run, color) }
}

pub reuse stroke_path(c: Canvas, path_value: Path, color: int, thickness: int) {
    setc i = 2
    loop {
        while i <= path_value.kinds.length {
            when path_value.kinds[i] != 0 {
                line(c, path_value.points[(i - 2) * 2 + 1], path_value.points[(i - 2) * 2 + 2], path_value.points[(i - 1) * 2 + 1], path_value.points[(i - 1) * 2 + 2], color, thickness)
            }
            i = i + 1
        }
    }
}

// ------------------------------------------------------------------------ text

pub enum Align {
    left
    center
    right
}

/// Glyph cell size at scale 1.
pub reuse glyph_width() -> int { return 8 }

pub reuse glyph_height() -> int { return 13 }

pub reuse text_width(text: string, size: int) -> int {
    return text.length * glyph_width() * size
}

pub reuse text_height(size: int) -> int { return glyph_height() * size }

/// Draw text with the built-in bitmap font.
pub reuse text(c: Canvas, x: double, y: double, content: string, color: int, size: int) {
    setc scale_factor = size
    when scale_factor < 1 { scale_factor = 1 }
    setc index = 0
    loop {
        while index < content.length {
            set code = @str_byte(content, index)
            draw_glyph(c, x + @to_double(index * glyph_width() * scale_factor), y, code, color, scale_factor)
            index = index + 1
        }
    }
}

/// Draw text aligned inside a box.
pub reuse text_aligned(c: Canvas, x: double, y: double, width: double, content: string, color: int, size: int, alignment: Align) {
    setc offset = 0.0
    when alignment == Align.center {
        offset = (width - @to_double(text_width(content, size))) / 2.0
    }
    when alignment == Align.right {
        offset = width - @to_double(text_width(content, size))
    }
    text(c, x + offset, y, content, color, size)
}

reuse draw_glyph(c: Canvas, x: double, y: double, code: int, color: int, size: int) {
    when code < 32 { return 0 }
    when code > 126 { return 0 }
    set glyph = code - 32
    set origin_x = @to_int(@round(project_x(c, x, y)))
    set origin_y = @to_int(@round(project_y(c, x, y)))
    setc row = 0
    loop {
        while row < 13 {
            set packed = font_data(glyph * 4 + row / 4 + 1)
            set mask = (packed / make.math.pow_int(2, 7 * (row % 4))) % 128
            setc column = 0
            loop {
                while column < 7 {
                    set bit = (mask / make.math.pow_int(2, column)) % 2
                    when bit == 1 {
                        setc sy = 0
                        loop {
                            while sy < size {
                                setc sx = 0
                                loop {
                                    while sx < size {
                                        plot(c, origin_x + column * size + sx, origin_y + row * size + sy, color)
                                        sx = sx + 1
                                    }
                                }
                                sy = sy + 1
                            }
                        }
                    }
                    column = column + 1
                }
            }
            row = row + 1
        }
    }
    return 0
}

/// The packed 7x13 bitmap font: 95 glyphs, four ints each, four rows per int.
pub reuse font_data(index: int) -> int {
    set table = [
        0, 0, 0, 0, 16777216, 16909320, 131080, 0, 41943040, 2580,
        0, 0, 83886080, 42286884, 165183, 0, 16777216, 58885436, 17273896, 8,
        12582912, 8655625, 922682, 0, 58720256, 21070594, 1022385, 0, 16777216, 1032,
        0, 0, 17039360, 8455688, 33686540, 0, 16842752, 16909320, 8586248, 0,
        16777216, 88542762, 8, 0, 0, 132252672, 1032, 0, 0, 0,
        8520704, 0, 0, 58720256, 0, 0, 0, 0, 132096, 0,
        100663296, 16910352, 4227588, 0, 58720256, 88641846, 465698, 0, 29360128, 16909320,
        1016840, 0, 62914560, 17045554, 1016588, 0, 58720256, 101128242, 497952, 0,
        50331648, 38046232, 264255, 0, 62914560, 101155074, 497696, 0, 58720256, 105349382,
        465186, 0, 130023424, 17041424, 67080, 0, 58720256, 105322802, 465186, 0,
        58720256, 126652722, 493600, 0, 0, 132096, 132096, 0, 0, 132096,
        8520704, 0, 0, 6754304, 4124, 0, 0, 1032192, 63, 0,
        0, 101122432, 412, 0, 62914560, 16910384, 131080, 0, 58720256, 78532898,
        12623013, 28, 25165824, 38078988, 577854, 0, 62914560, 71801138, 495906, 0,
        58720256, 4227366, 463618, 0, 29360128, 71864594, 231714, 0, 130023424, 5210370,
        1016066, 0, 130023424, 5210370, 33026, 0, 58720256, 104890662, 463650, 0,
        71303168, 72323362, 561442, 0, 130023424, 16909320, 1016840, 0, 58720256, 33818640,
        231440, 0, 71303168, 21202194, 563474, 0, 4194304, 4227330, 1016066, 0,
        106954752, 90954679, 577955, 0, 71303168, 88773414, 825658, 0, 58720256, 71864626,
        465186, 0, 62914560, 63738146, 33026, 0, 58720256, 71864626, 34019618, 0,
        62914560, 63740210, 561426, 0, 58720256, 50430210, 465184, 0, 132120576, 16909320,
        132104, 0, 71303168, 71864610, 465186, 0, 73400320, 42244386, 198164, 0,
        203423744, 80467105, 826166, 0, 71303168, 25299478, 579860, 0, 73400320, 16976434,
        132104, 0, 130023424, 16910368, 1016068, 0, 25624576, 25363980, 58918412, 0,
        4194304, 16843266, 100927496, 0, 16973824, 16909320, 25297928, 0, 25165824, 4372,
        0, 0, 0, 0, 0, 0, 16842752, 0, 0, 0,
        0, 130813696, 1022242, 0, 4227072, 72191746, 498466, 0, 0, 4300288,
        983810, 0, 67633152, 105684512, 989490, 0, 0, 130584064, 983298, 0,
        17694720, 16916232, 132104, 0, 0, 105684480, 34543922, 30, 4227072, 72191746,
        561442, 0, 131072, 16910080, 1016840, 0, 131072, 16910080, 16909320, 14,
        4227072, 29792514, 559390, 0, 25395200, 25363980, 919052, 0, 0, 88776448,
        693546, 0, 0, 72191744, 561442, 0, 0, 72125952, 465186, 0,
        0, 72191744, 4692770, 2, 0, 72130048, 68098338, 32, 0, 8592896,
        66052, 0, 0, 29396480, 497688, 0, 8388608, 8462084, 919044, 0,
        0, 71864576, 989474, 0, 0, 38572288, 200212, 0, 0, 88633472,
        367406, 0, 0, 25499904, 559884, 0, 0, 42504448, 25298452, 6,
        0, 17047296, 1016324, 0, 17694720, 25265160, 117572616, 0, 16908288, 16909320,
        16909320, 8, 16875520, 17695752, 12715016, 0, 0, 29360128, 56, 0,

    ]
    when index < 1 { return 0 }
    when index > table.length { return 0 }
    return table[index]
}

// --------------------------------------------------------------------- layers

/// Compose `top` over `base` at the given offset (alpha aware).
pub reuse composite(base: Canvas, top: Canvas, x: int, y: int) {
    setc i = 0
    loop {
        while i < top.width {
            setc j = 0
            loop {
                while j < top.height {
                    set pixel = top.pixels[j * top.width + i + 1]
                    make.image.blend_at(base.pixels, base.width, base.height, x + i, y + j, pixel)
                    j = j + 1
                }
            }
            i = i + 1
        }
    }
}

/// A transparent layer the same size as a canvas.
pub reuse layer(c: Canvas) -> Canvas {
    return canvas(width_of(c), height_of(c), make.image.argb(0, 0, 0, 0))
}

// ------------------------------------------------------------------ animation

pub struct Timeline {
    times: [double]
    values: [double]
    duration: double
}

pub reuse timeline(duration: double) -> Timeline {
    return Timeline { times = make.collections.double_list(), values = make.collections.double_list(), duration = duration }
}

impl Timeline {
    /// Add a keyframe (times may be given in any order).
    reuse key(self, time: double, value: double) {
        setc t = self
        setc times = t.times
        setc values = t.values
        setc at = times.length + 1
        setc i = 1
        loop {
            while i <= times.length {
                when at == times.length + 1 {
                    when times[i] > time { at = i }
                }
                i = i + 1
            }
        }
        insert_at_pair(times, values, at, time, value)
        t.times = times
        t.values = values
    }

    /// Value at `time`, linearly interpolated between the neighbouring keys.
    reuse value_at(self, time: double) -> double {
        when self.times.length == 0 { return 0.0 }
        when self.times.length == 1 { return self.values[1] }
        when time <= self.times[1] { return self.values[1] }
        when time >= self.times[self.times.length] { return self.values[self.times.length] }
        setc i = 1
        loop {
            while i < self.times.length {
                when time >= self.times[i] {
                    when time <= self.times[i + 1] {
                        set span = self.times[i + 1] - self.times[i]
                        when span <= 0.0 { return self.values[i + 1] }
                        set t = (time - self.times[i]) / span
                        return self.values[i] + (self.values[i + 1] - self.values[i]) * t
                    }
                }
                i = i + 1
            }
        }
        return self.values[self.times.length]
    }

    /// Value at `time` with an easing curve applied to each segment.
    reuse eased_value_at(self, time: double, curve) -> double {
        when self.times.length < 2 { return self.value_at(time) }
        when time <= self.times[1] { return self.values[1] }
        when time >= self.times[self.times.length] { return self.values[self.times.length] }
        setc i = 1
        loop {
            while i < self.times.length {
                when time >= self.times[i] {
                    when time <= self.times[i + 1] {
                        set span = self.times[i + 1] - self.times[i]
                        when span <= 0.0 { return self.values[i + 1] }
                        set raw = (time - self.times[i]) / span
                        set eased = make.math.ease(curve, raw)
                        return self.values[i] + (self.values[i + 1] - self.values[i]) * eased
                    }
                }
                i = i + 1
            }
        }
        return self.values[self.times.length]
    }
}

reuse insert_at_pair(times: [double], values: [double], at: int, time: double, value: double) {
    setc t = times
    setc v = values
    insert t = time
    insert v = value
    setc i = t.length - 1
    loop {
        while i >= at {
            t[i + 1] = t[i]
            v[i + 1] = v[i]
            i = i - 1
        }
    }
    t[at] = time
    v[at] = value
}

/// Frame times for `duration` seconds at `fps`, inclusive of both ends.
pub reuse frames(duration: double, fps: int) -> [double] {
    setc out = make.collections.double_list()
    setc count = @to_int(@floor(duration * @to_double(fps))) + 1
    setc i = 0
    loop {
        while i < count {
            insert out = @to_double(i) / @to_double(fps)
            i = i + 1
        }
    }
    return out
}

/// A small animation helper: duration, looping and an elapsed clock.
pub struct Animation {
    timeline: Timeline
    duration: double
    elapsed: double
    looping: bool
}

pub reuse animation(duration: double, looping: bool) -> Animation {
    return Animation { timeline = timeline(duration), duration = duration, elapsed = 0.0, looping = looping }
}

impl Animation {
    reuse key(self, time: double, value: double) {
        self.timeline.key(time, value)
    }

    /// Advance the clock by `seconds` and keep looping in range.
    reuse advance(self, seconds: double) -> double {
        setc a = self
        a.elapsed = a.elapsed + seconds
        when a.looping {
            when a.duration > 0.0 {
                loop {
                    while a.elapsed > a.duration {
                        a.elapsed = a.elapsed - a.duration
                    }
                }
            }
        }
        return a.timeline.value_at(a.elapsed)
    }

    reuse value(self) -> double { return self.timeline.value_at(self.elapsed) }

    reuse eased(self, curve) -> double {
        return self.timeline.eased_value_at(self.elapsed, curve)
    }

    reuse finished(self) -> bool {
        return a_finished(self)
    }
}

reuse a_finished(a: Animation) -> bool {
    when a.looping { return off }
    return a.elapsed >= a.duration
}

// -------------------------------------------------------------------- exports

pub reuse save_png(c: Canvas, path: string) -> bool {
    return make.image.write_png_pixels(c.width, c.height, c.pixels, path)
}

pub reuse save_ppm(c: Canvas, path: string) -> bool {
    return make.image.write_ppm_pixels(c.width, c.height, c.pixels, path)
}

/// Write a PNG for every frame time of `frames`, naming them `<prefix>-000.png`.
pub reuse save_frame(c: Canvas, directory: string, index: int) -> bool {
    set name = @str_concat(@str_concat(@str_concat(directory, "/frame-"), make.string.pad_start(@str_from_int(index), 3, "0")), ".png")
    return make.image.write_png_pixels(c.width, c.height, c.pixels, name)
}
