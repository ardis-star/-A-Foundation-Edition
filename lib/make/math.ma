// -A Foundation :: make.math
//
// Scalars, trigonometry, interpolation, easing, vectors, matrices, quaternions,
// geometry and noise. Everything here is pure computation on `double` and `int`,
// so it runs anywhere a Core Edition program runs.
//
// Vectors and matrices are structs, and structs are references, so a vector
// returned by `make.math.vec2(...)` can be handed to any drawing routine without
// copying. Methods never mutate the receiver — they return a new vector — which
// is what makes chaining read the same way as the maths:
//
//     set d = a.add(b).scale(0.5).normalize()
//
//     import make.math
//     block main(1) {
//         set a = make.math.vec2(3.0, 4.0)
//         aout("length ", A, a.len())
//     }

module make.math

// ----------------------------------------------------------------- constants

pub reuse pi() -> double { return 3.141592653589793 }
pub reuse tau() -> double { return 6.283185307179586 }
pub reuse e() -> double { return 2.718281828459045 }
pub reuse epsilon() -> double { return 1.0e-12 }

/// Degrees to radians.
pub reuse rad(x: double) -> double { return x * 3.141592653589793 / 180.0 }

/// Radians to degrees.
pub reuse deg(x: double) -> double { return x * 180.0 / 3.141592653589793 }

// ------------------------------------------------------------------- scalars

pub reuse min(a: double, b: double) -> double {
    when a < b { return a }
    return b
}

pub reuse max(a: double, b: double) -> double {
    when a > b { return a }
    return b
}

pub reuse min_int(a: int, b: int) -> int {
    when a < b { return a }
    return b
}

pub reuse max_int(a: int, b: int) -> int {
    when a > b { return a }
    return b
}

pub reuse abs(x: double) -> double { return @fabs(x) }

pub reuse abs_int(x: int) -> int {
    when x < 0 { return -x }
    return x
}

pub reuse floor(x: double) -> double { return @floor(x) }
pub reuse ceil(x: double) -> double { return @ceil(x) }
pub reuse round(x: double) -> double { return @round(x) }
pub reuse trunc(x: double) -> double { return @trunc(x) }
/// Integer power (exact, no floating point).
pub reuse pow_int(base: int, exponent: int) -> int {
    setc value = 1
    setc i = 0
    loop {
        while i < exponent {
            value = value * base
            i = i + 1
        }
    }
    return value
}

pub reuse sqrt(x: double) -> double { return @sqrt(x) }
pub reuse pow(x: double, y: double) -> double { return @pow(x, y) }
pub reuse sin(x: double) -> double { return @sin(x) }
pub reuse cos(x: double) -> double { return @cos(x) }
pub reuse tan(x: double) -> double { return @tan(x) }
pub reuse asin(x: double) -> double { return @asin(x) }
pub reuse acos(x: double) -> double { return @acos(x) }
pub reuse atan(x: double) -> double { return @atan(x) }
pub reuse atan2(y: double, x: double) -> double { return @atan2(y, x) }
pub reuse exp(x: double) -> double { return @exp(x) }
pub reuse log(x: double) -> double { return @log(x) }
pub reuse log2(x: double) -> double { return @log2(x) }
pub reuse log10(x: double) -> double { return @log10(x) }
pub reuse hypot(a: double, b: double) -> double { return @hypot(a, b) }
pub reuse fmod(a: double, b: double) -> double { return @fmod(a, b) }
pub reuse sign(x: double) -> double {
    when x < 0.0 { return -1.0 }
    when x > 0.0 { return 1.0 }
    return 0.0
}

/// Round to a fixed number of decimal places.
pub reuse round_to(x: double, places: int) -> double {
    set factor = @pow(10.0, @to_double(places))
    return @round(x * factor) / factor
}

pub reuse clamp(x: double, lo: double, hi: double) -> double {
    when x < lo { return lo }
    when x > hi { return hi }
    return x
}

pub reuse clamp01(x: double) -> double { return clamp(x, 0.0, 1.0) }

pub reuse clamp_int(x: int, lo: int, hi: int) -> int {
    when x < lo { return lo }
    when x > hi { return hi }
    return x
}

/// Linear interpolation: `t = 0` gives `a`, `t = 1` gives `b`.
pub reuse lerp(a: double, b: double, t: double) -> double {
    return a + (b - a) * t
}

/// Where `v` sits between `a` and `b`, clamped to `0..1`.
pub reuse inverse_lerp(a: double, b: double, v: double) -> double {
    when b == a { return 0.0 }
    return clamp01((v - a) / (b - a))
}

pub reuse remap(v: double, in_lo: double, in_hi: double, out_lo: double, out_hi: double) -> double {
    return lerp(out_lo, out_hi, inverse_lerp(in_lo, in_hi, v))
}

/// Smooth Hermite interpolation between two edges.
pub reuse smoothstep(edge0: double, edge1: double, x: double) -> double {
    set t = clamp01((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)
}

pub reuse step(edge: double, x: double) -> double {
    when x < edge { return 0.0 }
    return 1.0
}

/// Wrap `x` into `[lo, hi)`.
pub reuse wrap(x: double, lo: double, hi: double) -> double {
    set span = hi - lo
    when span <= 0.0 { return lo }
    setc r = @fmod(x - lo, span)
    when r < 0.0 { r = r + span }
    return lo + r
}

/// Move `current` towards `target` by at most `max_delta`.
pub reuse move_towards(current: double, target: double, max_delta: double) -> double {
    set delta = target - current
    when @fabs(delta) <= max_delta { return target }
    return current + sign(delta) * max_delta
}

pub reuse is_close(a: double, b: double, tolerance: double) -> bool {
    return @fabs(a - b) <= tolerance
}

// -------------------------------------------------------------------- easing

/// Named easing curves. `ease(curve, t)` evaluates one.
pub enum Ease {
    linear
    in_quad
    out_quad
    in_out_quad
    in_cubic
    out_cubic
    in_out_cubic
    in_sine
    out_sine
    in_out_sine
    out_bounce
    out_elastic
    in_out_back
}

pub reuse ease_linear(t: double) -> double { return t }

pub reuse ease_in_quad(t: double) -> double { return t * t }
pub reuse ease_out_quad(t: double) -> double { return 1.0 - (1.0 - t) * (1.0 - t) }

pub reuse ease_in_out_quad(t: double) -> double {
    when t < 0.5 { return 2.0 * t * t }
    set u = 1.0 - t
    return 1.0 - 2.0 * u * u
}

pub reuse ease_in_cubic(t: double) -> double { return t * t * t }

pub reuse ease_out_cubic(t: double) -> double {
    set u = 1.0 - t
    return 1.0 - u * u * u
}

pub reuse ease_in_out_cubic(t: double) -> double {
    when t < 0.5 { return 4.0 * t * t * t }
    set u = 1.0 - t
    return 1.0 - 4.0 * u * u * u
}

pub reuse ease_in_sine(t: double) -> double { return 1.0 - @cos(t * 1.5707963267948966) }
pub reuse ease_out_sine(t: double) -> double { return @sin(t * 1.5707963267948966) }

pub reuse ease_in_out_sine(t: double) -> double {
    return 0.5 * (1.0 - @cos(t * 3.141592653589793))
}

pub reuse ease_out_bounce(t: double) -> double {
    when t < 0.3636363636 {
        return 7.5625 * t * t
    }
    when t < 0.7272727272 {
        set u = t - 0.5454545454
        return 7.5625 * u * u + 0.75
    }
    when t < 0.9090909090 {
        set u = t - 0.8181818181
        return 7.5625 * u * u + 0.9375
    }
    set u = t - 0.9545454545
    return 7.5625 * u * u + 0.984375
}

pub reuse ease_out_elastic(t: double) -> double {
    when t <= 0.0 { return 0.0 }
    when t >= 1.0 { return 1.0 }
    set p = 0.3
    return @pow(2.0, -10.0 * t) * @sin((t - p / 4.0) * 6.283185307179586 / p) + 1.0
}

pub reuse ease_in_out_back(t: double) -> double {
    set c = 1.70158
    set s = c * 1.525
    when t < 0.5 {
        set u = 2.0 * t
        return 0.5 * (u * u * ((s + 1.0) * u - s))
    }
    set u = 2.0 * t - 2.0
    return 0.5 * (u * u * ((s + 1.0) * u + s) + 2.0)
}

/// Evaluate a named curve at `t` (clamped to `0..1`).
pub reuse ease(curve: Ease, t: double) -> double {
    set u = clamp01(t)
    when curve == Ease.linear { return u }
    when curve == Ease.in_quad { return ease_in_quad(u) }
    when curve == Ease.out_quad { return ease_out_quad(u) }
    when curve == Ease.in_out_quad { return ease_in_out_quad(u) }
    when curve == Ease.in_cubic { return ease_in_cubic(u) }
    when curve == Ease.out_cubic { return ease_out_cubic(u) }
    when curve == Ease.in_out_cubic { return ease_in_out_cubic(u) }
    when curve == Ease.in_sine { return ease_in_sine(u) }
    when curve == Ease.out_sine { return ease_out_sine(u) }
    when curve == Ease.in_out_sine { return ease_in_out_sine(u) }
    when curve == Ease.out_bounce { return ease_out_bounce(u) }
    when curve == Ease.out_elastic { return ease_out_elastic(u) }
    when curve == Ease.in_out_back { return ease_in_out_back(u) }
    return u
}

// ------------------------------------------------------------------- vectors

pub struct Vec2 {
    x: double
    y: double
}

pub reuse vec2(x: double, y: double) -> Vec2 {
    return Vec2 { x = x, y = y }
}

pub reuse vec2_zero() -> Vec2 {
    return Vec2 { x = 0.0, y = 0.0 }
}

pub reuse vec2_one() -> Vec2 {
    return Vec2 { x = 1.0, y = 1.0 }
}

impl Vec2 {
    reuse add(self, o: Vec2) -> Vec2 {
        return Vec2 { x = self.x + o.x, y = self.y + o.y }
    }

    reuse sub(self, o: Vec2) -> Vec2 {
        return Vec2 { x = self.x - o.x, y = self.y - o.y }
    }

    reuse scale(self, k: double) -> Vec2 {
        return Vec2 { x = self.x * k, y = self.y * k }
    }

    reuse negate(self) -> Vec2 {
        return Vec2 { x = -self.x, y = -self.y }
    }

    reuse len(self) -> double {
        return @hypot(self.x, self.y)
    }

    reuse len_squared(self) -> double {
        return self.x * self.x + self.y * self.y
    }

    reuse dot(self, o: Vec2) -> double {
        return self.x * o.x + self.y * o.y
    }

    /// 2D cross product: the signed area of the parallelogram.
    reuse cross(self, o: Vec2) -> double {
        return self.x * o.y - self.y * o.x
    }

    reuse distance(self, o: Vec2) -> double {
        return @hypot(self.x - o.x, self.y - o.y)
    }

    reuse normalize(self) -> Vec2 {
        set l = self.len()
        when l <= 1.0e-12 { return Vec2 { x = 0.0, y = 0.0 } }
        return Vec2 { x = self.x / l, y = self.y / l }
    }

    reuse lerp_to(self, o: Vec2, t: double) -> Vec2 {
        return Vec2 { x = self.x + (o.x - self.x) * t, y = self.y + (o.y - self.y) * t }
    }

    /// Rotate by `angle` radians around the origin.
    reuse rotate(self, angle: double) -> Vec2 {
        set c = @cos(angle)
        set s = @sin(angle)
        return Vec2 { x = self.x * c - self.y * s, y = self.x * s + self.y * c }
    }

    /// Rotate around `pivot`.
    reuse rotate_around(self, pivot: Vec2, angle: double) -> Vec2 {
        set c = @cos(angle)
        set s = @sin(angle)
        set dx = self.x - pivot.x
        set dy = self.y - pivot.y
        return Vec2 {
            x = pivot.x + dx * c - dy * s
            y = pivot.y + dx * s + dy * c
        }
    }

    reuse perpendicular(self) -> Vec2 {
        return Vec2 { x = -self.y, y = self.x }
    }

    /// Angle of the vector in radians, measured from the positive x axis.
    reuse angle(self) -> double {
        return @atan2(self.y, self.x)
    }

    reuse angle_to(self, o: Vec2) -> double {
        return @atan2(o.y - self.y, o.x - self.x)
    }

    reuse to_array(self) -> [double] {
        return [self.x, self.y]
    }
}

/// Vector from `(x1,y1)` to `(x2,y2)`.
pub reuse vec2_between(x1: double, y1: double, x2: double, y2: double) -> Vec2 {
    return Vec2 { x = x2 - x1, y = y2 - y1 }
}

/// Unit vector at `angle` radians.
pub reuse vec2_from_angle(angle: double) -> Vec2 {
    return Vec2 { x = @cos(angle), y = @sin(angle) }
}

pub struct Vec3 {
    x: double
    y: double
    z: double
}

pub reuse vec3(x: double, y: double, z: double) -> Vec3 {
    return Vec3 { x = x, y = y, z = z }
}

pub reuse vec3_zero() -> Vec3 {
    return Vec3 { x = 0.0, y = 0.0, z = 0.0 }
}

impl Vec3 {
    reuse add(self, o: Vec3) -> Vec3 {
        return Vec3 { x = self.x + o.x, y = self.y + o.y, z = self.z + o.z }
    }

    reuse sub(self, o: Vec3) -> Vec3 {
        return Vec3 { x = self.x - o.x, y = self.y - o.y, z = self.z - o.z }
    }

    reuse scale(self, k: double) -> Vec3 {
        return Vec3 { x = self.x * k, y = self.y * k, z = self.z * k }
    }

    reuse dot(self, o: Vec3) -> double {
        return self.x * o.x + self.y * o.y + self.z * o.z
    }

    reuse cross(self, o: Vec3) -> Vec3 {
        return Vec3 {
            x = self.y * o.z - self.z * o.y
            y = self.z * o.x - self.x * o.z
            z = self.x * o.y - self.y * o.x
        }
    }

    reuse len(self) -> double {
        return @sqrt(self.dot(self))
    }

    reuse normalize(self) -> Vec3 {
        set l = self.len()
        when l <= 1.0e-12 { return Vec3 { x = 0.0, y = 0.0, z = 0.0 } }
        return Vec3 { x = self.x / l, y = self.y / l, z = self.z / l }
    }

    reuse lerp_to(self, o: Vec3, t: double) -> Vec3 {
        return Vec3 {
            x = self.x + (o.x - self.x) * t
            y = self.y + (o.y - self.y) * t
            z = self.z + (o.z - self.z) * t
        }
    }

    reuse to_array(self) -> [double] {
        return [self.x, self.y, self.z]
    }
}

pub struct Vec4 {
    x: double
    y: double
    z: double
    w: double
}

pub reuse vec4(x: double, y: double, z: double, w: double) -> Vec4 {
    return Vec4 { x = x, y = y, z = z, w = w }
}

impl Vec4 {
    reuse dot(self, o: Vec4) -> double {
        return self.x * o.x + self.y * o.y + self.z * o.z + self.w * o.w
    }

    reuse len(self) -> double {
        return @sqrt(self.dot(self))
    }

    /// Drop `w`, giving the 3D point this vector represents.
    reuse to_vec3(self) -> Vec3 {
        return Vec3 { x = self.x, y = self.y, z = self.z }
    }
}

// ------------------------------------------------------------------ matrices

/// A 4x4 matrix, column-major like the maths textbooks: `m[column]` is a column
/// of four numbers. `identity`, `translate`, `scale` and `rotate_z` build the
/// usual affine transforms; `apply` transforms a point.
pub struct Mat4 {
    m: [double]
}

pub reuse mat4_identity() -> Mat4 {
    return Mat4 { m = [
        1.0, 0.0, 0.0, 0.0,
        0.0, 1.0, 0.0, 0.0,
        0.0, 0.0, 1.0, 0.0,
        0.0, 0.0, 0.0, 1.0
    ] }
}

pub reuse mat4_zero() -> Mat4 {
    return Mat4 { m = [
        0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 0.0
    ] }
}

/// Column-major index of row `r`, column `c` (both 0-based).
pub reuse mat_index(r: int, c: int) -> int {
    return c * 4 + r
}

pub reuse mat4_translate(tx: double, ty: double, tz: double) -> Mat4 {
    return Mat4 { m = [
        1.0, 0.0, 0.0, 0.0,
        0.0, 1.0, 0.0, 0.0,
        0.0, 0.0, 1.0, 0.0,
        tx, ty, tz, 1.0
    ] }
}

pub reuse mat4_scale(sx: double, sy: double, sz: double) -> Mat4 {
    return Mat4 { m = [
        sx, 0.0, 0.0, 0.0,
        0.0, sy, 0.0, 0.0,
        0.0, 0.0, sz, 0.0,
        0.0, 0.0, 0.0, 1.0
    ] }
}

pub reuse mat4_rotate_z(angle: double) -> Mat4 {
    set c = @cos(angle)
    set s = @sin(angle)
    return Mat4 { m = [
        c, s, 0.0, 0.0,
        -s, c, 0.0, 0.0,
        0.0, 0.0, 1.0, 0.0,
        0.0, 0.0, 0.0, 1.0
    ] }
}

pub reuse mat4_rotate_x(angle: double) -> Mat4 {
    set c = @cos(angle)
    set s = @sin(angle)
    return Mat4 { m = [
        1.0, 0.0, 0.0, 0.0,
        0.0, c, s, 0.0,
        0.0, -s, c, 0.0,
        0.0, 0.0, 0.0, 1.0
    ] }
}

pub reuse mat4_rotate_y(angle: double) -> Mat4 {
    set c = @cos(angle)
    set s = @sin(angle)
    return Mat4 { m = [
        c, 0.0, -s, 0.0,
        0.0, 1.0, 0.0, 0.0,
        s, 0.0, c, 0.0,
        0.0, 0.0, 0.0, 1.0
    ] }
}

impl Mat4 {
    reuse at(self, r: int, c: int) -> double {
        return self.m[c * 4 + r + 1]
    }

    /// `self * other`, applied right-to-left like the matrices themselves.
    reuse multiply(self, other: Mat4) -> Mat4 {
        setc out = mat4_zero()
        setc o = out.m
        setc r = 0
        loop {
            setc c = 0
            loop {
                setc sum = 0.0
                setc k = 0
                loop {
                    sum = sum + self.m[k * 4 + r + 1] * other.m[c * 4 + k + 1]
                    insert k = 1,
                    4
                }
                o[c * 4 + r + 1] = sum
                insert c = 1,
                4
            }
            insert r = 1,
            4
        }
        out.m = o
        return out
    }

    /// Transform a point (w = 1), including translation.
    reuse apply_point(self, p: Vec3) -> Vec3 {
        set x = self.m[1] * p.x + self.m[5] * p.y + self.m[9] * p.z + self.m[13]
        set y = self.m[2] * p.x + self.m[6] * p.y + self.m[10] * p.z + self.m[14]
        set z = self.m[3] * p.x + self.m[7] * p.y + self.m[11] * p.z + self.m[15]
        return Vec3 { x = x, y = y, z = z }
    }

    /// Transform a direction (w = 0), ignoring translation.
    reuse apply_vector(self, v: Vec3) -> Vec3 {
        set x = self.m[1] * v.x + self.m[5] * v.y + self.m[9] * v.z
        set y = self.m[2] * v.x + self.m[6] * v.y + self.m[10] * v.z
        set z = self.m[3] * v.x + self.m[7] * v.y + self.m[11] * v.z
        return Vec3 { x = x, y = y, z = z }
    }

    reuse transpose(self) -> Mat4 {
        setc out = mat4_zero()
        setc o = out.m
        setc r = 0
        loop {
            setc c = 0
            loop {
                o[r * 4 + c + 1] = self.m[c * 4 + r + 1]
                insert c = 1,
                4
            }
            insert r = 1,
            4
        }
        out.m = o
        return out
    }

    /// Inverse of an affine transform (rotation, scale, translation).
    reuse invert_affine(self) -> Mat4 {
        set a = self.m[1]
        set b = self.m[5]
        set c = self.m[9]
        set d = self.m[2]
        set e = self.m[6]
        set f = self.m[10]
        set g = self.m[3]
        set h = self.m[7]
        set i = self.m[11]
        set det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
        when @fabs(det) <= 1.0e-12 { return mat4_identity() }
        set inv = 1.0 / det
        set m00 = (e * i - f * h) * inv
        set m01 = (c * h - b * i) * inv
        set m02 = (b * f - c * e) * inv
        set m10 = (f * g - d * i) * inv
        set m11 = (a * i - c * g) * inv
        set m12 = (c * d - a * f) * inv
        set m20 = (d * h - e * g) * inv
        set m21 = (b * g - a * h) * inv
        set m22 = (a * e - b * d) * inv
        set tx = self.m[13]
        set ty = self.m[14]
        set tz = self.m[15]
        return Mat4 { m = [
            m00, m01, m02, 0.0,
            m10, m11, m12, 0.0,
            m20, m21, m22, 0.0,
            -(m00 * tx + m10 * ty + m20 * tz),
            -(m01 * tx + m11 * ty + m21 * tz),
            -(m02 * tx + m12 * ty + m22 * tz),
            1.0
        ] }
    }
}

/// One column of a 4x4 matrix as a vector.
pub reuse mat4_column(m: Mat4, c: int) -> [double] {
    return [m.m[c * 4 + 1], m.m[c * 4 + 2], m.m[c * 4 + 3], m.m[c * 4 + 4]]
}

// -------------------------------------------------------------- quaternions

pub struct Quat {
    x: double
    y: double
    z: double
    w: double
}

pub reuse quat_identity() -> Quat {
    return Quat { x = 0.0, y = 0.0, z = 0.0, w = 1.0 }
}

/// Rotation of `angle` radians around `axis` (normalized internally).
pub reuse quat_from_axis(axis: Vec3, angle: double) -> Quat {
    set a = axis.normalize()
    set half = angle * 0.5
    set s = @sin(half)
    return Quat { x = a.x * s, y = a.y * s, z = a.z * s, w = @cos(half) }
}

impl Quat {
    reuse normalize(self) -> Quat {
        set l = @sqrt(self.x * self.x + self.y * self.y + self.z * self.z + self.w * self.w)
        when l <= 1.0e-12 { return quat_identity() }
        return Quat { x = self.x / l, y = self.y / l, z = self.z / l, w = self.w / l }
    }

    reuse multiply(self, o: Quat) -> Quat {
        return Quat {
            x = self.w * o.x + self.x * o.w + self.y * o.z - self.z * o.y
            y = self.w * o.y - self.x * o.z + self.y * o.w + self.z * o.x
            z = self.w * o.z + self.x * o.y - self.y * o.x + self.z * o.w
            w = self.w * o.w - self.x * o.x - self.y * o.y - self.z * o.z
        }
    }

    /// Shortest-arc interpolation between two rotations.
    reuse slerp(self, o: Quat, t: double) -> Quat {
        setc dot = self.x * o.x + self.y * o.y + self.z * o.z + self.w * o.w
        setc ox = o.x
        setc oy = o.y
        setc oz = o.z
        setc ow = o.w
        when dot < 0.0 {
            dot = -dot
            ox = -ox
            oy = -oy
            oz = -oz
            ow = -ow
        }
        when dot > 0.9995 {
            set nx = self.x + (ox - self.x) * t
            set ny = self.y + (oy - self.y) * t
            set nz = self.z + (oz - self.z) * t
            set nw = self.w + (ow - self.w) * t
            return Quat { x = nx, y = ny, z = nz, w = nw }.normalize()
        }
        set theta = @acos(dot)
        set sin_theta = @sin(theta)
        set a = @sin((1.0 - t) * theta) / sin_theta
        set b = @sin(t * theta) / sin_theta
        return Quat {
            x = self.x * a + ox * b
            y = self.y * a + oy * b
            z = self.z * a + oz * b
            w = self.w * a + ow * b
        }.normalize()
    }

    reuse rotate(self, v: Vec3) -> Vec3 {
        set qx = self.x
        set qy = self.y
        set qz = self.z
        set qw = self.w
        set tx = 2.0 * (qy * v.z - qz * v.y)
        set ty = 2.0 * (qz * v.x - qx * v.z)
        set tz = 2.0 * (qx * v.y - qy * v.x)
        return Vec3 {
            x = v.x + qw * tx + (qy * tz - qz * ty)
            y = v.y + qw * ty + (qz * tx - qx * tz)
            z = v.z + qw * tz + (qx * ty - qy * tx)
        }
    }
}

// ------------------------------------------------------------------ geometry

pub reuse distance(x1: double, y1: double, x2: double, y2: double) -> double {
    return @hypot(x2 - x1, y2 - y1)
}

pub reuse distance_squared(x1: double, y1: double, x2: double, y2: double) -> double {
    set dx = x2 - x1
    set dy = y2 - y1
    return dx * dx + dy * dy
}

/// Point at `t` along the line from `a` to `b`.
pub reuse point_on_line(ax: double, ay: double, bx: double, by: double, t: double) -> Vec2 {
    return Vec2 { x = ax + (bx - ax) * t, y = ay + (by - ay) * t }
}

pub reuse point_in_rect(px: double, py: double, x: double, y: double, w: double, h: double) -> bool {
    when px < x { return off }
    when py < y { return off }
    when px > x + w { return off }
    when py > y + h { return off }
    return on
}

pub reuse point_in_circle(px: double, py: double, cx: double, cy: double, r: double) -> bool {
    return distance_squared(px, py, cx, cy) <= r * r
}

/// Shortest distance from a point to a line segment.
pub reuse distance_to_segment(px: double, py: double, ax: double, ay: double, bx: double, by: double) -> double {
    set dx = bx - ax
    set dy = by - ay
    set len_sq = dx * dx + dy * dy
    when len_sq <= 1.0e-12 { return @hypot(px - ax, py - ay) }
    set t = clamp01(((px - ax) * dx + (py - ay) * dy) / len_sq)
    return @hypot(px - (ax + t * dx), py - (ay + t * dy))
}

/// Quadratic Bezier point at `t`.
pub reuse bezier2(ax: double, ay: double, bx: double, by: double, cx: double, cy: double, t: double) -> Vec2 {
    set u = 1.0 - t
    set w0 = u * u
    set w1 = 2.0 * u * t
    set w2 = t * t
    return Vec2 { x = ax * w0 + bx * w1 + cx * w2, y = ay * w0 + by * w1 + cy * w2 }
}

/// Cubic Bezier point at `t`.
pub reuse bezier3(
    ax: double, ay: double,
    bx: double, by: double,
    cx: double, cy: double,
    dx: double, dy: double,
    t: double
) -> Vec2 {
    set u = 1.0 - t
    set w0 = u * u * u
    set w1 = 3.0 * u * u * t
    set w2 = 3.0 * u * t * t
    set w3 = t * t * t
    return Vec2 {
        x = ax * w0 + bx * w1 + cx * w2 + dx * w3
        y = ay * w0 + by * w1 + cy * w2 + dy * w3
    }
}

/// Catmull-Rom interpolation between `p1` and `p2`, using `p0`/`p3` as tangent
/// neighbours. `t` runs from 0 to 1.
pub reuse catmull_rom(
    x0: double, y0: double,
    x1: double, y1: double,
    x2: double, y2: double,
    x3: double, y3: double,
    t: double
) -> Vec2 {
    set t2 = t * t
    set t3 = t2 * t
    set x = 0.5 * ((2.0 * x1)
        + (-x0 + x2) * t
        + (2.0 * x0 - 5.0 * x1 + 4.0 * x2 - x3) * t2
        + (-x0 + 3.0 * x1 - 3.0 * x2 + x3) * t3)
    set y = 0.5 * ((2.0 * y1)
        + (-y0 + y2) * t
        + (2.0 * y0 - 5.0 * y1 + 4.0 * y2 - y3) * t2
        + (-y0 + 3.0 * y1 - 3.0 * y2 + y3) * t3)
    return Vec2 { x = x, y = y }
}

/// Angle in radians between two vectors.
pub reuse angle_between(a: Vec2, b: Vec2) -> double {
    set d = a.normalize().dot(b.normalize())
    return @acos(clamp(d, -1.0, 1.0))
}

/// Average of a list of numbers.
pub reuse mean(values: [double]) -> double {
    when values.length == 0 { return 0.0 }
    setc total = 0.0
    each v in values { total = total + v }
    return total / @to_double(values.length)
}

pub reuse variance(values: [double]) -> double {
    when values.length == 0 { return 0.0 }
    set mu = mean(values)
    setc total = 0.0
    each v in values {
        set d = v - mu
        total = total + d * d
    }
    return total / @to_double(values.length)
}

// ---------------------------------------------------------------- randomness

/// A double in `[lo, hi)`.
pub reuse rand(lo: double, hi: double) -> double {
    set unit = @to_double(random(0, 1000000)) / 1000000.0
    return lo + (hi - lo) * unit
}

/// An int in `[lo, hi]` (inclusive, like `random`).
pub reuse rand_int(lo: int, hi: int) -> int {
    return random(lo, hi)
}

pub reuse rand_bool() -> bool {
    return random(0, 1) == 1
}

pub reuse rand_sign() -> double {
    when random(0, 1) == 1 { return 1.0 }
    return -1.0
}

/// Gaussian sample (mean 0, standard deviation 1) by the Box-Muller transform.
pub reuse rand_gaussian() -> double {
    setc u = rand(1.0e-9, 1.0)
    set v = rand(0.0, 6.283185307179586)
    return @sqrt(-2.0 * @log(u)) * @cos(v)
}

/// Pick a random element of a non-empty array.
pub reuse rand_element<T>(items: [T]) -> int {
    when items.length == 0 { return 0 }
    return random(1, items.length)
}

/// Shuffle an array in place (the array is shared with the caller).
pub reuse shuffle<T>(items: [T]) -> bool {
    // Arrays are shared references: a `setc` binding of the parameter is what
    // makes the elements writable here, and the caller sees the new order.
    setc slots = items
    setc i = slots.length
    loop {
        when i > 1 {
            set j = random(1, i)
            set a = slots[i]
            set b = slots[j]
            slots[i] = b
            slots[j] = a
        }
        insert i = -1,
        slots.length - 1
    }
    return on
}

// --------------------------------------------------------------------- noise

/// A cheap deterministic hash of two integers into `[0, 1)`.
reuse hash01(ix: int, iy: int) -> double {
    setc h = ix * 374761393 + iy * 668265263
    h = h * 1274126177
    h = @bswap(h)
    setc positive = h % 1000003
    when positive < 0 { positive = -positive }
    return @to_double(positive) / 1000003.0
}

/// Smooth value noise in `[0, 1)` with unit-sized cells.
pub reuse noise2(x: double, y: double) -> double {
    set x0 = @floor(x)
    set y0 = @floor(y)
    set fx = x - x0
    set fy = y - y0
    set ix = @to_int(x0)
    set iy = @to_int(y0)
    set sx = fx * fx * (3.0 - 2.0 * fx)
    set sy = fy * fy * (3.0 - 2.0 * fy)
    set n00 = hash01(ix, iy)
    set n10 = hash01(ix + 1, iy)
    set n01 = hash01(ix, iy + 1)
    set n11 = hash01(ix + 1, iy + 1)
    set a = n00 + (n10 - n00) * sx
    set b = n01 + (n11 - n01) * sx
    return a + (b - a) * sy
}

/// Fractal Brownian motion on top of `noise2`.
pub reuse fbm2(x: double, y: double, octaves: int, persistence: double) -> double {
    setc total = 0.0
    setc amplitude = 1.0
    setc frequency = 1.0
    setc norm = 0.0
    setc i = 0
    loop {
        total = total + noise2(x * frequency, y * frequency) * amplitude
        norm = norm + amplitude
        amplitude = amplitude * persistence
        frequency = frequency * 2.0
        insert i = 1,
        octaves
    }
    when norm <= 0.0 { return 0.0 }
    return total / norm
}
