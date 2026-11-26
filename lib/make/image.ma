// -A Foundation :: make.image
//
// Pixels, PNG, colour maths and the operations that every drawing program needs.
//
// Pixels are 32-bit `0xAARRGGBB` integers in a plain -A array, so an image is
// cheap to create, copy and pass around. PNG files are written with stored
// (uncompressed) deflate blocks and read with a full inflate implementation, so
// Foundation reads the PNGs other programs write without any external library.
//
//     import make.image
//     block main(1) {
//         set canvas = make.image.create(64, 64, make.image.rgb(30, 30, 40))
//         make.image.fill_rect(canvas, 8, 8, 48, 48, make.image.rgb(255, 120, 0))
//         when make.image.save_png(canvas, "out.png") { aout("wrote out.png") }
//     }

module make.image

import make.collections
import make.string

// ------------------------------------------------------------------- colours

pub reuse argb(a: int, r: int, g: int, b: int) -> int {
    return (clamp_byte(a) * 16777216) + (clamp_byte(r) * 65536) + (clamp_byte(g) * 256) + clamp_byte(b)
}

pub reuse rgb(r: int, g: int, b: int) -> int {
    return argb(255, r, g, b)
}

reuse clamp_byte(value: int) -> int {
    when value < 0 { return 0 }
    when value > 255 { return 255 }
    return value
}

pub reuse alpha_of(pixel: int) -> int { return (pixel / 16777216) % 256 }

pub reuse red_of(pixel: int) -> int { return (pixel / 65536) % 256 }

pub reuse green_of(pixel: int) -> int { return (pixel / 256) % 256 }

pub reuse blue_of(pixel: int) -> int { return pixel % 256 }

pub reuse with_alpha(pixel: int, alpha: int) -> int {
    return argb(alpha, red_of(pixel), green_of(pixel), blue_of(pixel))
}

/// Fade an opaque colour to `alpha` (0-255).
pub reuse fade(color: int, alpha: int) -> int { return with_alpha(color, alpha) }

pub reuse hex_color(text: string) -> int {
    setc body = text
    when make.string.starts_with(body, "#") { body = make.string.slice_from(body, 1) }
    when body.length == 3 {
        set r = make.string.from_hex(@str_concat(@str_slice(body, 0, 1), @str_slice(body, 0, 1)))
        set g = make.string.from_hex(@str_concat(@str_slice(body, 1, 1), @str_slice(body, 1, 1)))
        set b = make.string.from_hex(@str_concat(@str_slice(body, 2, 1), @str_slice(body, 2, 1)))
        when r.ok { when g.ok { when b.ok { return rgb(r.value, g.value, b.value) } } }
    }
    when body.length == 6 {
        set r = make.string.from_hex(@str_slice(body, 0, 2))
        set g = make.string.from_hex(@str_slice(body, 2, 2))
        set b = make.string.from_hex(@str_slice(body, 4, 2))
        when r.ok { when g.ok { when b.ok { return rgb(r.value, g.value, b.value) } } }
    }
    return rgb(0, 0, 0)
}

/// "#rrggbb" text for a colour.
pub reuse to_hex(color: int) -> string {
    setc out = "#"
    out = @str_concat(out, pad2(make.string.to_hex(red_of(color))))
    out = @str_concat(out, pad2(make.string.to_hex(green_of(color))))
    out = @str_concat(out, pad2(make.string.to_hex(blue_of(color))))
    return out
}

reuse pad2(text: string) -> string {
    when text.length >= 2 { return text }
    return @str_concat("0", text)
}

/// Linear mix of two colours (t in 0..1).
pub reuse mix(left: int, right: int, t: double) -> int {
    setc amount = t
    when amount < 0.0 { amount = 0.0 }
    when amount > 1.0 { amount = 1.0 }
    set r = @to_int(@to_double(red_of(left)) + (@to_double(red_of(right)) - @to_double(red_of(left))) * amount)
    set g = @to_int(@to_double(green_of(left)) + (@to_double(green_of(right)) - @to_double(green_of(left))) * amount)
    set b = @to_int(@to_double(blue_of(left)) + (@to_double(blue_of(right)) - @to_double(blue_of(left))) * amount)
    set a = @to_int(@to_double(alpha_of(left)) + (@to_double(alpha_of(right)) - @to_double(alpha_of(left))) * amount)
    return argb(a, r, g, b)
}

/// Source-over composition of `top` onto `bottom`.
pub reuse blend(bottom: int, top: int) -> int {
    set top_alpha = alpha_of(top)
    when top_alpha == 0 { return bottom }
    when top_alpha == 255 { return top }
    set bottom_alpha = alpha_of(bottom)
    set t = @to_double(top_alpha) / 255.0
    set r = @to_int(@to_double(red_of(top)) * t + @to_double(red_of(bottom)) * (1.0 - t))
    set g = @to_int(@to_double(green_of(top)) * t + @to_double(green_of(bottom)) * (1.0 - t))
    set b = @to_int(@to_double(blue_of(top)) * t + @to_double(blue_of(bottom)) * (1.0 - t))
    setc a = top_alpha + @to_int(@to_double(bottom_alpha) * (1.0 - t))
    when a > 255 { a = 255 }
    return argb(a, r, g, b)
}

// -------------------------------------------------------------------- images

pub struct Image {
    width: int
    height: int
    pixels: [int]
}

/// An empty `width` x `height` image filled with `background`. Sizes below one
/// pixel are clamped to one rather than failing, so drawing code never has to
/// guard against an empty layout.
pub reuse create(width: int, height: int, background: int) -> Image {
    setc w = width
    setc h = height
    when w < 1 { w = 1 }
    when h < 1 { h = 1 }
    setc pixels = make.collections.int_list()
    setc i = 1
    loop {
        while i <= w * h {
            insert pixels = background
            i = i + 1
        }
    }
    return Image { width = w, height = h, pixels = pixels }
}

pub reuse width_of(image: Image) -> int { return image.width }

pub reuse height_of(image: Image) -> int { return image.height }

pub reuse pixel_count(image: Image) -> int { return image.width * image.height }

pub reuse inside(image: Image, x: int, y: int) -> bool {
    when x < 0 { return off }
    when y < 0 { return off }
    when x >= image.width { return off }
    when y >= image.height { return off }
    return on
}

/// Pixel at (x, y); 0 outside the image.
pub reuse get_pixel(image: Image, x: int, y: int) -> int {
    when inside(image, x, y) == off { return 0 }
    return image.pixels[y * image.width + x + 1]
}

/// Replace the pixel at (x, y), ignoring coordinates outside the image.
pub reuse set_pixel(image: Image, x: int, y: int, color: int) {
    when inside(image, x, y) == off { return 0 }
    setc holder = image
    setc pixels = holder.pixels
    pixels[y * image.width + x + 1] = color
    return 1
}

/// Blend `color` over the pixel at (x, y).
pub reuse blend_pixel(image: Image, x: int, y: int, color: int) {
    when inside(image, x, y) == off { return 0 }
    set under = get_pixel(image, x, y)
    set_pixel(image, x, y, blend(under, color))
    return 1
}

pub reuse fill(image: Image, color: int) {
    setc holder = image
    setc pixels = holder.pixels
    setc i = 1
    loop {
        while i <= image.width * image.height {
            pixels[i] = color
            i = i + 1
        }
    }
}

pub reuse fill_rect(image: Image, x: int, y: int, width: int, height: int, color: int) {
    setc row = y
    loop {
        while row < y + height {
            setc column = x
            loop {
                while column < x + width {
                    blend_pixel(image, column, row, color)
                    column = column + 1
                }
            }
            row = row + 1
        }
    }
}

/// Copy of an image.
pub reuse clone(image: Image) -> Image {
    setc pixels = make.collections.int_list()
    setc i = 1
    loop {
        while i <= image.width * image.height {
            insert pixels = image.pixels[i]
            i = i + 1
        }
    }
    return Image { width = image.width, height = image.height, pixels = pixels }
}

/// "64x64 (4096 pixels)".
pub reuse describe(image: Image) -> string {
    setc out = @str_from_int(image.width)
    out = @str_concat(out, "x")
    out = @str_concat(out, @str_from_int(image.height))
    out = @str_concat(out, " (")
    out = @str_concat(out, @str_from_int(pixel_count(image)))
    out = @str_concat(out, " pixels)")
    return out
}

// ------------------------------------------------------------- linear gradients

/// Fill with a horizontal or vertical two-colour gradient.
pub reuse gradient_fill(image: Image, from: int, to: int, horizontal: bool) {
    setc y = 0
    loop {
        while y < image.height {
            setc x = 0
            loop {
                while x < image.width {
                    setc t = 0.0
                    when horizontal {
                        when image.width > 1 { t = @to_double(x) / @to_double(image.width - 1) }
                    }
                    anyelse {
                        when image.height > 1 { t = @to_double(y) / @to_double(image.height - 1) }
                    }
                    set_pixel(image, x, y, mix(from, to, t))
                    x = x + 1
                }
            }
            y = y + 1
        }
    }
}

// ------------------------------------------------------------- transformations

pub reuse crop(image: Image, x: int, y: int, width: int, height: int) -> Image {
    setc out = create(max_int_plain(1, width), max_int_plain(1, height), 0)
    setc row = 0
    loop {
        while row < height {
            setc column = 0
            loop {
                while column < width {
                    set_pixel(out, column, row, get_pixel(image, x + column, y + row))
                    column = column + 1
                }
            }
            row = row + 1
        }
    }
    return out
}

reuse max_int_plain(a: int, b: int) -> int {
    when a > b { return a }
    return b
}

pub reuse flip_horizontal(image: Image) -> Image {
    setc out = create(image.width, image.height, 0)
    setc y = 0
    loop {
        while y < image.height {
            setc x = 0
            loop {
                while x < image.width {
                    set_pixel(out, image.width - 1 - x, y, get_pixel(image, x, y))
                    x = x + 1
                }
            }
            y = y + 1
        }
    }
    return out
}

pub reuse flip_vertical(image: Image) -> Image {
    setc out = create(image.width, image.height, 0)
    setc y = 0
    loop {
        while y < image.height {
            setc x = 0
            loop {
                while x < image.width {
                    set_pixel(out, x, image.height - 1 - y, get_pixel(image, x, y))
                    x = x + 1
                }
            }
            y = y + 1
        }
    }
    return out
}

/// Rotate a quarter turn clockwise.
pub reuse rotate_90(image: Image) -> Image {
    setc out = create(image.height, image.width, 0)
    setc y = 0
    loop {
        while y < image.height {
            setc x = 0
            loop {
                while x < image.width {
                    set_pixel(out, image.height - 1 - y, x, get_pixel(image, x, y))
                    x = x + 1
                }
            }
            y = y + 1
        }
    }
    return out
}

pub reuse rotate_180(image: Image) -> Image { return rotate_90(rotate_90(image)) }

pub reuse rotate_270(image: Image) -> Image { return rotate_90(rotate_180(image)) }

/// Nearest-neighbour resize: exact colours, no blending.
pub reuse resize_nearest(image: Image, width: int, height: int) -> Image {
    setc out = create(width, height, 0)
    setc y = 0
    loop {
        while y < height {
            set source_y = y * image.height / height
            setc x = 0
            loop {
                while x < width {
                    set source_x = x * image.width / width
                    set_pixel(out, x, y, get_pixel(image, source_x, source_y))
                    x = x + 1
                }
            }
            y = y + 1
        }
    }
    return out
}

/// Bilinear resize: smoother, and the right default for scaling artwork.
pub reuse resize(image: Image, width: int, height: int) -> Image {
    setc out = create(width, height, 0)
    setc y = 0
    loop {
        while y < height {
            set source_y = @to_double(y) * @to_double(image.height - 1) / @to_double(max_int_plain(height - 1, 1))
            set y0 = @to_int(@floor(source_y))
            setc y1 = y0 + 1
            when y1 >= image.height { y1 = image.height - 1 }
            set fy = source_y - @to_double(y0)
            setc x = 0
            loop {
                while x < width {
                    set source_x = @to_double(x) * @to_double(image.width - 1) / @to_double(max_int_plain(width - 1, 1))
                    set x0 = @to_int(@floor(source_x))
                    setc x1 = x0 + 1
                    when x1 >= image.width { x1 = image.width - 1 }
                    set fx = source_x - @to_double(x0)
                    set top = mix(get_pixel(image, x0, y0), get_pixel(image, x1, y0), fx)
                    set bottom = mix(get_pixel(image, x0, y1), get_pixel(image, x1, y1), fx)
                    set_pixel(out, x, y, mix(top, bottom, fy))
                    x = x + 1
                }
            }
            y = y + 1
        }
    }
    return out
}

// ------------------------------------------------------------------- filters

pub reuse grayscale(image: Image) {
    setc holder = image
    setc pixels = holder.pixels
    setc total = pixel_count(image)
    setc i = 1
    loop {
        while i <= total {
            set pixel = pixels[i]
            set value = (red_of(pixel) * 30 + green_of(pixel) * 59 + blue_of(pixel) * 11) / 100
            pixels[i] = argb(alpha_of(pixel), value, value, value)
            i = i + 1
        }
    }
}

pub reuse invert(image: Image) {
    setc holder = image
    setc pixels = holder.pixels
    setc total = pixel_count(image)
    setc i = 1
    loop {
        while i <= total {
            set pixel = pixels[i]
            pixels[i] = argb(alpha_of(pixel), 255 - red_of(pixel), 255 - green_of(pixel), 255 - blue_of(pixel))
            i = i + 1
        }
    }
}

/// Multiply every channel by `factor` (1.0 leaves the image unchanged).
pub reuse brightness(image: Image, factor: double) {
    setc holder = image
    setc pixels = holder.pixels
    setc total = pixel_count(image)
    setc i = 1
    loop {
        while i <= total {
            set pixel = pixels[i]
            set r = clamp_byte(@to_int(@to_double(red_of(pixel)) * factor))
            set g = clamp_byte(@to_int(@to_double(green_of(pixel)) * factor))
            set b = clamp_byte(@to_int(@to_double(blue_of(pixel)) * factor))
            pixels[i] = argb(alpha_of(pixel), r, g, b)
            i = i + 1
        }
    }
}

/// Push channels away from (or towards) mid gray.
pub reuse contrast(image: Image, factor: double) {
    setc holder = image
    setc pixels = holder.pixels
    setc total = pixel_count(image)
    setc i = 1
    loop {
        while i <= total {
            set pixel = pixels[i]
            set r = clamp_byte(@to_int((@to_double(red_of(pixel)) - 127.5) * factor + 127.5))
            set g = clamp_byte(@to_int((@to_double(green_of(pixel)) - 127.5) * factor + 127.5))
            set b = clamp_byte(@to_int((@to_double(blue_of(pixel)) - 127.5) * factor + 127.5))
            pixels[i] = argb(alpha_of(pixel), r, g, b)
            i = i + 1
        }
    }
}

/// Multiply colour channels by `color`'s (a tint). Alpha is preserved.
pub reuse tint(image: Image, color: int) {
    setc holder = image
    setc pixels = holder.pixels
    setc total = pixel_count(image)
    setc i = 1
    loop {
        while i <= total {
            set pixel = pixels[i]
            set r = red_of(pixel) * red_of(color) / 255
            set g = green_of(pixel) * green_of(color) / 255
            set b = blue_of(pixel) * blue_of(color) / 255
            pixels[i] = argb(alpha_of(pixel), r, g, b)
            i = i + 1
        }
    }
}

/// Black or white depending on luminance (threshold 0-255).
pub reuse threshold(image: Image, cutoff: int) {
    setc holder = image
    setc pixels = holder.pixels
    setc total = pixel_count(image)
    setc i = 1
    loop {
        while i <= total {
            set pixel = pixels[i]
            set value = (red_of(pixel) * 30 + green_of(pixel) * 59 + blue_of(pixel) * 11) / 100
            when value >= cutoff {
                pixels[i] = argb(alpha_of(pixel), 255, 255, 255)
            }
            anyelse {
                pixels[i] = argb(alpha_of(pixel), 0, 0, 0)
            }
            i = i + 1
        }
    }
}

/// Box blur with a square radius; `radius` of 1 softens gently.
pub reuse blur(image: Image, radius: int) -> Image {
    when radius <= 0 { return clone(image) }
    setc out = clone(image)
    setc y = 0
    loop {
        while y < image.height {
            setc x = 0
            loop {
                while x < image.width {
                    setc total_r = 0
                    setc total_g = 0
                    setc total_b = 0
                    setc total_a = 0
                    setc count = 0
                    setc dy = 0 - radius
                    loop {
                        while dy <= radius {
                            setc dx = 0 - radius
                            loop {
                                while dx <= radius {
                                    set dxc = x + dx
                                    set dyc = y + dy
                                    when inside(image, dxc, dyc) {
                                        set sample = get_pixel(image, dxc, dyc)
                                        total_r = total_r + red_of(sample)
                                        total_g = total_g + green_of(sample)
                                        total_b = total_b + blue_of(sample)
                                        total_a = total_a + alpha_of(sample)
                                        count = count + 1
                                    }
                                    dx = dx + 1
                                }
                            }
                            dy = dy + 1
                        }
                    }
                    when count > 0 {
                        set_pixel(out, x, y, argb(total_a / count, total_r / count, total_g / count, total_b / count))
                    }
                    x = x + 1
                }
            }
            y = y + 1
        }
    }
    return out
}

/// Sharpen by subtracting a blurred copy.
pub reuse sharpen(image: Image, strength: double) -> Image {
    set softened = blur(image, 1)
    setc out = clone(image)
    setc out_pixels = out.pixels
    setc i = 1
    loop {
        while i <= pixel_count(image) {
            set a = image.pixels[i]
            set b = softened.pixels[i]
            set r = clamp_byte(@to_int(@to_double(red_of(a)) + (@to_double(red_of(a)) - @to_double(red_of(b))) * strength))
            set g = clamp_byte(@to_int(@to_double(green_of(a)) + (@to_double(green_of(a)) - @to_double(green_of(b))) * strength))
            set bl = clamp_byte(@to_int(@to_double(blue_of(a)) + (@to_double(blue_of(a)) - @to_double(blue_of(b))) * strength))
            out_pixels[i] = argb(alpha_of(a), r, g, bl)
            i = i + 1
        }
    }
    return out
}

// ---------------------------------------------------------------- byte buffers
//
// A byte buffer is a raw allocation plus a write cursor; PNG data is assembled
// byte by byte and then handed to `@file_write_bytes` in one call.

reuse put8(buffer: ptr<int>, at: int, value: int) {
    @mem_write8_at(buffer, at, value % 256)
}

reuse get8(buffer: ptr<int>, at: int) -> int { return @mem_read8_at(buffer, at) }

reuse put16(buffer: ptr<int>, at: int, value: int) {
    @mem_write8_at(buffer, at, value % 256)
    @mem_write8_at(buffer, at + 1, (value / 256) % 256)
}

/// PNG stores integers most-significant byte first.
reuse put32(buffer: ptr<int>, at: int, value: int) {
    @mem_write8_at(buffer, at + 3, value % 256)
    @mem_write8_at(buffer, at + 2, (value / 256) % 256)
    @mem_write8_at(buffer, at + 1, (value / 65536) % 256)
    @mem_write8_at(buffer, at, (value / 16777216) % 256)
}

reuse read16(buffer: ptr<int>, at: int) -> int {
    return get8(buffer, at) + get8(buffer, at + 1) * 256
}

reuse read32(buffer: ptr<int>, at: int) -> int {
    return get8(buffer, at + 3) + get8(buffer, at + 2) * 256 + get8(buffer, at + 1) * 65536 + get8(buffer, at) * 16777216
}

/// CRC-32 (the PNG/zlib polynomial), table driven.
pub reuse crc32(buffer: ptr<int>, start: int, length: int) -> int {
    setc xor_table = build_xor_table()
    setc table = build_crc_table(xor_table)
    setc crc = 4294967295
    setc i = 0
    loop {
        while i < length {
            set byte = get8(buffer, start + i)
            set index = xor_byte(xor_table, crc % 256, byte)
            crc = xor_with(xor_table, table[index + 1], crc / 256)
            i = i + 1
        }
    }
    return xor_with(xor_table, crc, 4294967295)
}

/// Bitwise exclusive-or (the language has no `^` operator).
///
/// XOR is built from a 4-bit table: 256 entries, then one lookup per nibble.
/// The table is local to each checksum run, which keeps the hot loop free of
/// divisions without relying on module state.
reuse build_xor_table() -> [int] {
    setc table = make.collections.int_list()
    setc a = 0
    loop {
        while a < 16 {
            setc b = 0
            loop {
                while b < 16 {
                    setc result = 0
                    setc place = 1
                    setc left = a
                    setc right = b
                    setc i = 0
                    loop {
                        while i < 4 {
                            set left_bit = left % 2
                            set right_bit = right % 2
                            when left_bit != right_bit { result = result + place }
                            left = left / 2
                            right = right / 2
                            place = place * 2
                            i = i + 1
                        }
                    }
                    insert table = result
                    b = b + 1
                }
            }
            a = a + 1
        }
    }
    return table
}

reuse xor_byte(table: [int], left: int, right: int) -> int {
    set low_left = left % 16
    set low_right = right % 16
    set high_left = (left / 16) % 16
    set high_right = (right / 16) % 16
    return table[low_left * 16 + low_right + 1] + table[high_left * 16 + high_right + 1] * 16
}

reuse xor_with(table: [int], left: int, right: int) -> int {
    setc a = left
    setc b = right
    when a < 0 { a = a + 4294967296 }
    when b < 0 { b = b + 4294967296 }
    setc result = 0
    setc place = 1
    setc i = 0
    loop {
        while i < 8 {
            set nibble_a = a % 16
            set nibble_b = b % 16
            result = result + table[nibble_a * 16 + nibble_b + 1] * place
            a = a / 16
            b = b / 16
            place = place * 16
            i = i + 1
        }
    }
    return result
}

/// XOR of two 32-bit values (public convenience form).
pub reuse xor_of(left: int, right: int) -> int {
    setc table = build_xor_table()
    return xor_with(table, left, right)
}

/// 32-bit XOR (historical name).
pub reuse xor32(left: int, right: int) -> int {
    return xor_of(left, right)
}

/// The 256-entry CRC table for the PNG/zlib polynomial.
reuse build_crc_table(xor_table: [int]) -> [int] {
    setc table = make.collections.int_list()
    setc n = 0
    loop {
        while n < 256 {
            setc c = n
            setc k = 0
            loop {
                while k < 8 {
                    when c % 2 == 1 {
                        c = xor_with(xor_table, c / 2, 3988292384)
                    }
                    anyelse { c = c / 2 }
                    k = k + 1
                }
            }
            insert table = c
            n = n + 1
        }
    }
    return table
}

/// Adler-32 checksum used by zlib.
pub reuse adler32(buffer: ptr<int>, start: int, length: int) -> int {
    setc a = 1
    setc b = 0
    setc i = 0
    loop {
        while i < length {
            a = (a + get8(buffer, start + i)) % 65521
            b = (b + a) % 65521
            i = i + 1
        }
    }
    return b * 65536 + a
}

// ---------------------------------------------------------------- PNG writing

reuse png_chunk(out: ptr<int>, at: int, kind: string, data_start: int, data_length: int, scratch: ptr<int>) -> int {
    put32(out, at, data_length)
    setc cursor = at + 4
    setc i = 0
    loop {
        while i < 4 {
            put8(out, cursor + i, @str_byte(kind, i))
            i = i + 1
        }
    }
    setc j = 0
    loop {
        while j < data_length {
            put8(out, cursor + 4 + j, get8(scratch, data_start + j))
            j = j + 1
        }
    }
    setc crc = crc32(out, cursor, 4 + data_length)
    put32(out, cursor + 4 + data_length, crc)
    return cursor + 8 + data_length
}

/// Write an image as a PNG file (8-bit RGBA, stored deflate blocks).
pub reuse save_png(image: Image, path: string) -> bool {
    set width = image.width
    set height = image.height
    set raw_length = height * (1 + width * 4)
    set raw = @alloc(raw_length + 16)
    setc row = 0
    loop {
        while row < height {
            put8(raw, row * (1 + width * 4), 0)
            setc column = 0
            loop {
                while column < width {
                    set pixel = image.pixels[row * width + column + 1]
                    set base = row * (1 + width * 4) + 1 + column * 4
                    put8(raw, base, red_of(pixel))
                    put8(raw, base + 1, green_of(pixel))
                    put8(raw, base + 2, blue_of(pixel))
                    put8(raw, base + 3, alpha_of(pixel))
                    column = column + 1
                }
            }
            row = row + 1
        }
    }
    // zlib wrapper plus stored deflate blocks.
    setc blocks = raw_length / 65535
    when raw_length % 65535 > 0 { blocks = blocks + 1 }
    set zipped_length = raw_length + 2 + 4 + blocks * 5 + 8
    set zipped = @alloc(zipped_length + 16)
    put8(zipped, 0, 120)
    put8(zipped, 1, 1)
    setc written = 2
    setc offset = 0
    setc chunk_index = 0
    loop {
        while chunk_index < blocks {
            setc size = 65535
            when offset + size > raw_length { size = raw_length - offset }
            setc last = 0
            when chunk_index == blocks - 1 { last = 1 }
            put8(zipped, written, last)
            put16(zipped, written + 1, size)
            put16(zipped, written + 3, 0 - size - 1 + 65536)
            setc i = 0
            loop {
                while i < size {
                    put8(zipped, written + 5 + i, get8(raw, offset + i))
                    i = i + 1
                }
            }
            written = written + 5 + size
            offset = offset + size
            chunk_index = chunk_index + 1
        }
    }
    put32(zipped, written, adler32(raw, 0, raw_length))
    written = written + 4
    // IHDR payload.
    set ihdr = @alloc(32)
    put32(ihdr, 0, width)
    put32(ihdr, 4, height)
    put8(ihdr, 8, 8)
    put8(ihdr, 9, 6)
    put8(ihdr, 10, 0)
    put8(ihdr, 11, 0)
    put8(ihdr, 12, 0)
    set total = 8 + (12 + 13) + (12 + written) + 12
    set out = @alloc(total + 16)
    put8(out, 0, 137)
    put8(out, 1, 80)
    put8(out, 2, 78)
    put8(out, 3, 71)
    put8(out, 4, 13)
    put8(out, 5, 10)
    put8(out, 6, 26)
    put8(out, 7, 10)
    setc at = png_chunk(out, 8, "IHDR", 0, 13, ihdr)
    setc at2 = png_chunk(out, at, "IDAT", 0, written, zipped)
    setc at3 = png_chunk(out, at2, "IEND", 0, 0, ihdr)
    when at3 != total { return off }
    return @file_write_bytes(path, out, total)
}

// ------------------------------------------------------------- PPM (fallback)

/// Write a binary PPM (P6); readable by every image tool, no compression.
pub reuse save_ppm(image: Image, path: string) -> bool {
    set header = @str_concat("P6\n", @str_concat(@str_from_int(image.width), @str_concat(" ", @str_concat(@str_from_int(image.height), "\n255\n"))))
    set body = @alloc(image.width * image.height * 3 + 16)
    setc i = 0
    loop {
        while i < image.width * image.height {
            set pixel = image.pixels[i + 1]
            put8(body, i * 3, red_of(pixel))
            put8(body, i * 3 + 1, green_of(pixel))
            put8(body, i * 3 + 2, blue_of(pixel))
            i = i + 1
        }
    }
    set out = @alloc(header.length + image.width * image.height * 3 + 16)
    setc k = 0
    loop {
        while k < header.length {
            put8(out, k, @str_byte(header, k))
            k = k + 1
        }
    }
    setc j = 0
    loop {
        while j < image.width * image.height * 3 {
            put8(out, header.length + j, get8(body, j))
            j = j + 1
        }
    }
    return @file_write_bytes(path, out, header.length + image.width * image.height * 3)
}

/// Read a binary PPM (P6) or PGM (P5) file.
pub reuse load_ppm(path: string) {
    when @file_exists(path) == off { fail @str_concat("no such file: ", path) }
    set size = @file_size(path)
    when size <= 0 { fail @str_concat("empty image file: ", path) }
    set buffer = @alloc(size + 16)
    set got = @file_read_bytes(path, buffer, size)
    when got < 15 { fail "file is too small to be a PPM" }
    set magic = str_slice_chars(buffer, 0, 2)
    when magic != "P6" {
        when magic != "P5" { fail @str_concat("not a PPM/PGM file: ", path) }
    }
    setc offset = 2
    setc width = 0
    setc height = 0
    setc maximum = 255
    setc fields = 0
    setc scanning = on
    loop {
        while scanning {
            when offset < got {
                set byte = get8(buffer, offset)
                when byte == 35 {
                    // Comment: skip to the end of the line.
                    setc skipping = on
                    loop {
                        while skipping {
                            when offset < got {
                                when get8(buffer, offset) == 10 { skipping = off }
                                offset = offset + 1
                            }
                            anyelse { skipping = off }
                        }
                    }
                }
                when byte == 32 { offset = offset + 1 }
                when byte == 9 { offset = offset + 1 }
                when byte == 10 { offset = offset + 1 }
                when byte == 13 { offset = offset + 1 }
                when byte >= 48 {
                    when byte <= 57 {
                        setc value = 0
                        setc digits = on
                        loop {
                            while digits {
                                when offset < got {
                                    set next = get8(buffer, offset)
                                    when next >= 48 {
                                        when next <= 57 {
                                            value = value * 10 + (next - 48)
                                            offset = offset + 1
                                        }
                                        anyelse { digits = off }
                                    }
                                    anyelse { digits = off }
                                }
                                anyelse { digits = off }
                            }
                        }
                        fields = fields + 1
                        when fields == 1 { width = value }
                        when fields == 2 { height = value }
                        when fields == 3 { maximum = value }
                    }
                }
                when fields >= 3 { scanning = off }
            }
            anyelse { scanning = off }
        }
    }
    offset = offset + 1
    when width <= 0 { fail "PPM header has no width" }
    when height <= 0 { fail "PPM header has no height" }
    setc image = create(width, height, 0)
    setc pixels = image.pixels
    setc channels = 3
    when magic == "P5" { channels = 1 }
    when got < offset + width * height * channels {
        fail "PPM data is truncated"
    }
    setc i = 0
    loop {
        while i < width * height {
            setc r = get8(buffer, offset + i * channels)
            setc g = r
            setc b = r
            when channels == 3 {
                g = get8(buffer, offset + i * channels + 1)
                b = get8(buffer, offset + i * channels + 2)
            }
            when maximum != 255 {
                r = r * 255 / maximum
                g = g * 255 / maximum
                b = b * 255 / maximum
            }
            pixels[i + 1] = rgb(r, g, b)
            i = i + 1
        }
    }
    return image
}

reuse str_slice_chars(buffer: ptr<int>, start: int, length: int) -> string {
    return @str_from_bytes(@ptr_add(buffer, start), length)
}

// ------------------------------------------------------------------ inflating
//
// A complete DEFLATE decoder (stored, fixed and dynamic Huffman blocks) in the
// shape of Mark Adler's `puff.c`: canonical Huffman tables are rebuilt per
// block and codes are decoded bit by bit, which keeps the code short enough to
// audit while still reading every PNG worth reading.

pub struct ZState {
    source: ptr<int>
    source_length: int
    out: ptr<int>
    out_capacity: int
    out_length: int
    pos: int
    bitbuf: int
    bitcount: int
    failed: bool
    message: string
}

reuse zstate(source: ptr<int>, source_length: int, out: ptr<int>, out_capacity: int) -> ZState {
    return ZState {
        source = source,
        source_length = source_length,
        out = out,
        out_capacity = out_capacity,
        out_length = 0,
        pos = 0,
        bitbuf = 0,
        bitcount = 0,
        failed = off,
        message = ""
    }
}

reuse z_fail(z: ZState, message: string) {
    when z.failed == off {
        setc s = z
        s.failed = on
        s.message = message
    }
}

/// Next `count` bits (LSB first), or -1 at the end of the stream.
reuse z_bits(z: ZState, count: int) -> int {
    setc s = z
    loop {
        while s.bitcount < count {
            when s.pos < s.source_length {
                set value = get8(s.source, s.pos)
                s.pos = s.pos + 1
                s.bitbuf = s.bitbuf + value * pow2(s.bitcount)
                s.bitcount = s.bitcount + 8
            }
            anyelse { return -1 }
        }
    }
    set mask = pow2(count)
    setc result = s.bitbuf % mask
    s.bitbuf = s.bitbuf / mask
    s.bitcount = s.bitcount - count
    return result
}

reuse pow2(exponent: int) -> int {
    setc value = 1
    setc i = 0
    loop {
        while i < exponent {
            value = value * 2
            i = i + 1
        }
    }
    return value
}

reuse z_put(z: ZState, byte: int) {
    setc s = z
    when s.out_length < s.out_capacity {
        @mem_write8_at(s.out, s.out_length, byte)
        s.out_length = s.out_length + 1
    }
    anyelse { z_fail(s, "output buffer is too small") }
}

/// Build canonical Huffman tables: counts per length, then symbols in order.
reuse huffman_build(lengths: [int], count: int, counts_table: [int], symbol_table: [int]) {
    setc counts = counts_table
    setc symbols = symbol_table
    setc i = 0
    loop {
        while i <= 15 {
            counts[i + 1] = 0
            i = i + 1
        }
    }
    setc n = 0
    loop {
        while n < count {
            counts[lengths[n + 1] + 1] = counts[lengths[n + 1] + 1] + 1
            n = n + 1
        }
    }
    setc offsets = make.collections.int_list()
    setc sum = 0
    setc len = 1
    loop {
        while len <= 15 {
            insert offsets = sum
            sum = sum + counts[len + 1]
            len = len + 1
        }
    }
    setc k = 0
    loop {
        while k < count {
            set bits = lengths[k + 1]
            when bits != 0 {
                symbols[offsets[bits] + 1] = k
                offsets[bits] = offsets[bits] + 1
            }
            k = k + 1
        }
    }
}

/// Decode one symbol with the given tables, or -1 when the code is invalid.
reuse huffman_decode(z: ZState, counts: [int], symbols: [int]) -> int {
    setc code = 0
    setc first = 0
    setc index = 0
    setc len = 1
    loop {
        while len <= 15 {
            set bit = z_bits(z, 1)
            when bit < 0 { return -1 }
            code = code + bit
            set count = counts[len + 1]
            when code - count < first {
                return symbols[index + (code - first) + 1]
            }
            index = index + count
            first = first + count
            first = first * 2
            code = code * 2
            len = len + 1
        }
    }
    return -1
}

reuse length_base() -> [int] {
    return [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
}

reuse length_extra() -> [int] {
    return [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
}

reuse distance_base() -> [int] {
    return [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
}

reuse distance_extra() -> [int] {
    return [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
}

reuse fixed_lengths() -> [int] {
    setc lengths = make.collections.int_list()
    setc i = 0
    loop {
        while i < 288 {
            setc bits = 8
            when i >= 144 { bits = 9 }
            when i >= 256 { bits = 7 }
            when i >= 280 { bits = 8 }
            insert lengths = bits
            i = i + 1
        }
    }
    return lengths
}

reuse fixed_distance_lengths() -> [int] {
    setc lengths = make.collections.int_list()
    setc i = 0
    loop {
        while i < 30 {
            insert lengths = 5
            i = i + 1
        }
    }
    return lengths
}

reuse codes_block(z: ZState, lengths: [int], distance_lengths: [int]) -> int {
    setc counts = make.collections.int_list()
    setc symbols = make.collections.int_list()
    setc i = 0
    loop {
        while i <= 16 {
            insert counts = 0
            i = i + 1
        }
    }
    setc s = 0
    loop {
        while s < 288 {
            insert symbols = 0
            s = s + 1
        }
    }
    setc distance_counts = make.collections.int_list()
    setc distance_symbols = make.collections.int_list()
    setc j = 0
    loop {
        while j <= 16 {
            insert distance_counts = 0
            j = j + 1
        }
    }
    setc sd = 0
    loop {
        while sd < 30 {
            insert distance_symbols = 0
            sd = sd + 1
        }
    }
    huffman_build(lengths, 288, counts, symbols)
    huffman_build(distance_lengths, 30, distance_counts, distance_symbols)
    set base = length_base()
    set extra = length_extra()
    set distance_base_list = distance_base()
    set distance_extra_list = distance_extra()
    setc going = on
    loop {
        while going {
            set symbol = huffman_decode(z, counts, symbols)
            when symbol < 0 {
                z_fail(z, "bad literal/length code")
                going = off
            }
            when symbol >= 0 {
                when symbol < 256 { z_put(z, symbol) }
                anyelse {
                    when symbol == 256 { going = off }
                    anyelse {
                        set index = symbol - 257
                        when index > 28 {
                            z_fail(z, "bad length code")
                            going = off
                        }
                        anyelse {
                            setc length = base[index + 1]
                            set extra_bits = extra[index + 1]
                            when extra_bits > 0 {
                                set more = z_bits(z, extra_bits)
                                when more < 0 {
                                    z_fail(z, "truncated length")
                                    going = off
                                }
                                anyelse { length = length + more }
                            }
                            set distance_symbol = huffman_decode(z, distance_counts, distance_symbols)
                            when distance_symbol < 0 {
                                z_fail(z, "bad distance code")
                                going = off
                            }
                            anyelse {
                                setc distance = distance_base_list[distance_symbol + 1]
                                set distance_bits = distance_extra_list[distance_symbol + 1]
                                when distance_bits > 0 {
                                    set more_distance = z_bits(z, distance_bits)
                                    when more_distance < 0 {
                                        z_fail(z, "truncated distance")
                                        going = off
                                    }
                                    anyelse { distance = distance + more_distance }
                                }
                                setc copied = 0
                                loop {
                                    while copied < length {
                                        when z.failed { copied = length + 1 }
                                        anyelse {
                                            set from = z.out_length - distance
                                            when from < 0 {
                                                z_fail(z, "distance before the start of the data")
                                                copied = length + 1
                                            }
                                            anyelse {
                                                z_put(z, get8(z.out, from))
                                                copied = copied + 1
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            when z.failed { going = off }
        }
    }
}

reuse dynamic_block(z: ZState) -> int {
    set hlit = z_bits(z, 5)
    set hdist = z_bits(z, 5)
    set hclen = z_bits(z, 4)
    when hlit < 0 { z_fail(z, "truncated block header") return 0 }
    when hdist < 0 { z_fail(z, "truncated block header") return 0 }
    when hclen < 0 { z_fail(z, "truncated block header") return 0 }
    setc literals = hlit + 257
    setc distances = hdist + 1
    setc code_count = hclen + 4
    set order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
    setc code_lengths = make.collections.int_list()
    setc i = 0
    loop {
        while i < 19 {
            insert code_lengths = 0
            i = i + 1
        }
    }
    setc k = 0
    loop {
        while k < code_count {
            set bits = z_bits(z, 3)
            when bits < 0 { z_fail(z, "truncated code lengths") return 0 }
            code_lengths[order[k + 1] + 1] = bits
            k = k + 1
        }
    }
    setc counts = make.collections.int_list()
    setc symbols = make.collections.int_list()
    setc j = 0
    loop {
        while j <= 16 {
            insert counts = 0
            j = j + 1
        }
    }
    setc sj = 0
    loop {
        while sj < 19 {
            insert symbols = 0
            sj = sj + 1
        }
    }
    huffman_build(code_lengths, 19, counts, symbols)
    setc lengths = make.collections.int_list()
    setc m = 0
    loop {
        while m < literals + distances {
            insert lengths = 0
            m = m + 1
        }
    }
    setc filled = 0
    setc going = on
    loop {
        while going {
            when filled >= literals + distances { going = off }
            anyelse {
                set symbol = huffman_decode(z, counts, symbols)
                when symbol < 0 {
                    z_fail(z, "bad code length code")
                    going = off
                }
                anyelse {
                    when symbol < 16 {
                        lengths[filled + 1] = symbol
                        filled = filled + 1
                    }
                    anyelse {
                        setc repeat = 0
                        setc value = 0
                        when symbol == 16 {
                            when filled == 0 {
                                z_fail(z, "repeat with no previous length")
                                going = off
                            }
                            anyelse {
                                value = lengths[filled]
                                set extra_repeat = z_bits(z, 2)
                                when extra_repeat < 0 { z_fail(z, "truncated repeat") going = off }
                                anyelse { repeat = 3 + extra_repeat }
                            }
                        }
                        when symbol == 17 {
                            set extra_repeat = z_bits(z, 3)
                            when extra_repeat < 0 { z_fail(z, "truncated repeat") going = off }
                            anyelse { repeat = 3 + extra_repeat }
                        }
                        when symbol == 18 {
                            set extra_repeat = z_bits(z, 7)
                            when extra_repeat < 0 { z_fail(z, "truncated repeat") going = off }
                            anyelse { repeat = 11 + extra_repeat }
                        }
                        setc copied = 0
                        loop {
                            while copied < repeat {
                                when filled < literals + distances {
                                    lengths[filled + 1] = value
                                    filled = filled + 1
                                }
                                copied = copied + 1
                            }
                        }
                    }
                }
            }
        }
    }
    when z.failed { return 0 }
    setc literal_lengths = make.collections.int_list()
    setc distance_lengths = make.collections.int_list()
    setc n = 0
    loop {
        while n < literals {
            insert literal_lengths = lengths[n + 1]
            n = n + 1
        }
    }
    setc d = 0
    loop {
        while d < distances {
            insert distance_lengths = lengths[literals + d + 1]
            d = d + 1
        }
    }
    // The fixed decoder expects 288 literal codes and 30 distance codes.
    setc pad = literals
    loop {
        while pad < 288 {
            insert literal_lengths = 0
            pad = pad + 1
        }
    }
    setc pad_distance = distances
    loop {
        while pad_distance < 30 {
            insert distance_lengths = 0
            pad_distance = pad_distance + 1
        }
    }
    codes_block(z, literal_lengths, distance_lengths)
    return 1
}

reuse stored_block(z: ZState) -> int {
    // Discard the remaining bits of the current byte.
    setc s = z
    s.bitbuf = 0
    s.bitcount = 0
    set length = read16(s.source, s.pos)
    set complement = read16(s.source, s.pos + 2)
    when length < 0 { z_fail(s, "truncated stored block") return 0 }
    when length + complement != 65535 { z_fail(s, "stored block length mismatch") return 0 }
    s.pos = s.pos + 4
    setc i = 0
    loop {
        while i < length {
            when s.pos < s.source_length {
                z_put(s, get8(s.source, s.pos))
                s.pos = s.pos + 1
            }
            anyelse {
                z_fail(s, "truncated stored block data")
                i = length + 1
            }
            i = i + 1
        }
    }
    return length
}

/// Inflate a raw DEFLATE stream; `fail` when the data is corrupt.
pub reuse inflate(source: ptr<int>, source_length: int, out: ptr<int>, out_capacity: int) {
    setc z = zstate(source, source_length, out, out_capacity)
    setc going = on
    loop {
        while going {
            set last = z_bits(z, 1)
            set kind = z_bits(z, 2)
            when last < 0 { z_fail(z, "truncated block header") going = off }
            when last >= 0 {
                when z.failed { going = off }
                anyelse {
                    when kind == 0 { stored_block(z) }
                    when kind == 1 { codes_block(z, fixed_lengths(), fixed_distance_lengths()) }
                    when kind == 2 { dynamic_block(z) }
                    when kind == 3 { z_fail(z, "reserved block type") }
                    when last == 1 { going = off }
                }
            }
        }
    }
    when z.failed { fail z.message }
    return z.out_length
}

// ----------------------------------------------------------------- PNG reading

/// Read a PNG file (8-bit, colour types 0/2/3/4/6, no interlacing).
pub reuse load_png(path: string) {
    when @file_exists(path) == off { fail @str_concat("no such file: ", path) }
    set size = @file_size(path)
    when size < 45 { fail @str_concat("not a PNG file: ", path) }
    set data = @alloc(size + 16)
    set got = @file_read_bytes(path, data, size)
    when got < 45 { fail @str_concat("not a PNG file: ", path) }
    when get8(data, 0) != 137 {
        fail @str_concat("not a PNG file: ", path)
    }
    setc width = 0
    setc height = 0
    setc depth = 8
    setc color_type = 6
    setc interlace = 0
    setc palette = make.collections.int_list()
    setc transparency = make.collections.int_list()
    setc palette_size = 0
    setc idat = @alloc(size + 16)
    setc idat_length = 0
    setc saw_header = off
    setc at = 8
    setc going = on
    loop {
        while going {
            when at + 8 > got { going = off }
            anyelse {
                set length = read32(data, at)
                set kind = four_cc(data, at + 4)
                when length < 0 { going = off }
                when at + 12 + length > got { going = off }
                when kind == "IHDR" {
                    width = read32(data, at + 8)
                    height = read32(data, at + 12)
                    depth = get8(data, at + 16)
                    color_type = get8(data, at + 17)
                    interlace = get8(data, at + 20)
                    saw_header = on
                }
                when kind == "PLTE" {
                    palette_size = length / 3
                    setc p = 0
                    loop {
                        while p < palette_size {
                            insert palette = rgb(get8(data, at + 8 + p * 3), get8(data, at + 9 + p * 3), get8(data, at + 10 + p * 3))
                            p = p + 1
                        }
                    }
                }
                when kind == "tRNS" {
                    setc q = 0
                    loop {
                        while q < length {
                            insert transparency = get8(data, at + 8 + q)
                            q = q + 1
                        }
                    }
                }
                when kind == "IDAT" {
                    setc c = 0
                    loop {
                        while c < length {
                            @mem_write8_at(idat, idat_length, get8(data, at + 8 + c))
                            idat_length = idat_length + 1
                            c = c + 1
                        }
                    }
                }
                when kind == "IEND" { going = off }
                at = at + 12 + length
            }
        }
    }
    when saw_header == off { fail @str_concat("PNG has no header: ", path) }
    when width <= 0 { fail @str_concat("PNG has no width: ", path) }
    when height <= 0 { fail @str_concat("PNG has no height: ", path) }
    when interlace != 0 { fail "interlaced PNGs are not supported" }
    when depth != 8 { fail @str_concat(@str_concat("only 8-bit PNGs are supported, found ", @str_from_int(depth)), "-bit") }
    setc channels = 4
    when color_type == 2 { channels = 3 }
    when color_type == 0 { channels = 1 }
    when color_type == 4 { channels = 2 }
    when color_type == 3 { channels = 1 }
    when color_type == 6 { channels = 4 }
    when idat_length < 8 { fail @str_concat(@str_concat("PNG has no image data (idat ", @str_from_int(idat_length)), @str_concat(", file ", @str_concat(@str_from_int(got), ")"))) }
    // The two-byte zlib header must be a multiple of 31 (RFC 1950).
    when (get8(idat, 0) * 256 + get8(idat, 1)) % 31 != 0 {
        fail "PNG data is not a zlib stream"
    }
    set stride = width * channels + 1
    set raw_length = height * stride
    set raw = @alloc(raw_length + 16)
    set inflated = inflate(@ptr_add(idat, 2), idat_length - 2, raw, raw_length)?
    when inflated < raw_length {
        fail @str_concat(@str_concat("PNG data is short: ", @str_from_int(inflated)), " bytes")
    }
    // Undo the per-row filters.
    setc i = 0
    setc previous = @alloc(width * channels + 16)
    setc line = @alloc(width * channels + 16)
    loop {
        while i <= width * channels {
            @mem_write8_at(previous, i, 0)
            i = i + 1
        }
    }
    setc image = create(width, height, 0)
    setc row = 0
    loop {
        while row < height {
            set filter = get8(raw, row * stride)
            setc x = 0
            loop {
                while x < width * channels {
                    setc value = get8(raw, row * stride + 1 + x)
                    setc left = 0
                    when x >= channels { left = get8(line, x - channels) }
                    setc up = get8(previous, x)
                    setc up_left = 0
                    when x >= channels { up_left = get8(previous, x - channels) }
                    when filter == 1 { value = (value + left) % 256 }
                    when filter == 2 { value = (value + up) % 256 }
                    when filter == 3 { value = (value + (left + up) / 2) % 256 }
                    when filter == 4 { value = (value + paeth(left, up, up_left)) % 256 }
                    @mem_write8_at(line, x, value)
                    x = x + 1
                }
            }
            // Convert the unfiltered row into pixels.
            setc column = 0
            loop {
                while column < width {
                    setc base = column * channels
                    setc r = 0
                    setc g = 0
                    setc b = 0
                    setc a = 255
                    when color_type == 0 {
                        r = get8(line, base)
                        g = r
                        b = r
                    }
                    when color_type == 2 {
                        r = get8(line, base)
                        g = get8(line, base + 1)
                        b = get8(line, base + 2)
                    }
                    when color_type == 3 {
                        set index = get8(line, base)
                        when index < palette_size {
                            set entry = palette[index + 1]
                            r = red_of(entry)
                            g = green_of(entry)
                            b = blue_of(entry)
                        }
                        when index < transparency.length { a = transparency[index + 1] }
                    }
                    when color_type == 4 {
                        r = get8(line, base)
                        g = r
                        b = r
                        a = get8(line, base + 1)
                    }
                    when color_type == 6 {
                        r = get8(line, base)
                        g = get8(line, base + 1)
                        b = get8(line, base + 2)
                        a = get8(line, base + 3)
                    }
                    set_pixel(image, column, row, argb(a, r, g, b))
                    column = column + 1
                }
            }
            setc copy = 0
            loop {
                while copy < width * channels {
                    @mem_write8_at(previous, copy, get8(line, copy))
                    copy = copy + 1
                }
            }
            row = row + 1
        }
    }
    return image
}

reuse paeth(left: int, up: int, up_left: int) -> int {
    set estimate = left + up - up_left
    set distance_left = absolute(estimate - left)
    set distance_up = absolute(estimate - up)
    set distance_corner = absolute(estimate - up_left)
    when distance_left <= distance_up {
        when distance_left <= distance_corner { return left }
    }
    when distance_up <= distance_corner { return up }
    return up_left
}

reuse absolute(value: int) -> int {
    when value < 0 { return -value }
    return value
}

reuse four_cc(buffer: ptr<int>, at: int) -> string {
    setc out = ""
    setc i = 0
    loop {
        while i < 4 {
            out = @str_concat(out, @str_from_bytes(@ptr_add(buffer, at + i), 1))
            i = i + 1
        }
    }
    return out
}

/// Names of the chunks in a PNG file, in order (diagnostics).
pub reuse png_chunks(path: string) -> string {
    set size = @file_size(path)
    set data = @alloc(size + 16)
    set got = @file_read_bytes(path, data, size)
    setc out = ""
    setc at = 8
    setc going = on
    loop {
        while going {
            when at + 8 > got { going = off }
            anyelse {
                setc length = read32(data, at)
                setc kind = four_cc(data, at + 4)
                out = @str_concat(out, kind)
                out = @str_concat(out, @str_concat("(", @str_concat(@str_from_int(length), ")")))
                out = @str_concat(out, " ")
                at = at + 12 + length
            }
        }
    }
    return out
}

// ---------------------------------------------------- plain-buffer interop
//
// Core cannot name another module's struct type, so packages exchange pixels as
// (width, height, array) triples through these functions.

/// Wrap an existing pixel array as an image.
pub reuse from_pixels(width: int, height: int, pixels: [int]) -> Image {
    return Image { width = width, height = height, pixels = pixels }
}

/// The pixel array of an image (shared, not a copy).
pub reuse pixels_of(image: Image) -> [int] { return image.pixels }

/// An empty pixel array of `width * height` cells.
pub reuse new_pixels(width: int, height: int, background: int) -> [int] {
    setc pixels = []
    setc total = width * height
    setc i = 1
    loop {
        while i <= total {
            insert pixels = background
            i = i + 1
        }
    }
    return pixels
}

/// Blend `color` into a raw pixel buffer at (x, y), ignoring out-of-range cells.
pub reuse blend_at(pixels: [int], width: int, height: int, x: int, y: int, color: int) {
    when x < 0 { return 0 }
    when y < 0 { return 0 }
    when x >= width { return 0 }
    when y >= height { return 0 }
    setc buffer = pixels
    set index = y * width + x + 1
    set under = buffer[index]
    buffer[index] = blend(under, color)
    return 1
}

/// Write a raw pixel buffer as a PNG.
pub reuse write_png_pixels(width: int, height: int, pixels: [int], path: string) -> bool {
    return save_png(from_pixels(width, height, pixels), path)
}

/// Write a raw pixel buffer as a PPM.
pub reuse write_ppm_pixels(width: int, height: int, pixels: [int], path: string) -> bool {
    return save_ppm(from_pixels(width, height, pixels), path)
}
