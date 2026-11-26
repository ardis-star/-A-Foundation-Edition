// -A Foundation :: make.collections
//
// Lists, maps, sets, stacks, queues, sorting and searching.
//
// -A arrays are already dynamic, ordered and heterogeneous, so the list helpers
// here are thin, predictable functions over them rather than a parallel type
// that would only get in the way. The two map types are concrete
// (`StringMap` for text keys, `IntMap` for integer keys) because the language
// types containers statically; `map_*` covers any other pair of key/value types
// with two parallel arrays.
//
//     import make.collections
//     block main(1) {
//         setc names = []
//         make.collections.push(names, "ana")
//         make.collections.sort_strings(names)
//     }

module make.collections

import make.string

// --------------------------------------------------------------------- lists

/// Typed empty lists. `[]` on its own carries no element type, so start a list
/// you intend to grow with one of these and every helper below can infer `T`.
pub reuse string_list() -> [string] { return [] }

pub reuse int_list() -> [int] { return [] }

pub reuse double_list() -> [double] { return [] }

pub reuse bool_list() -> [bool] { return [] }


/// Append `value` to `items` (the array is shared with the caller).
pub reuse push<T>(items: [T], value: T) -> int {
    setc target = items
    insert target = value
    return target.length
}

/// Append several values from another array.
pub reuse extend<T>(items: [T], more: [T]) -> int {
    setc target = items
    setc i = 1
    loop {
        while i <= more.length {
            insert target = more[i]
            i = i + 1
        }
    }
    return target.length
}

pub reuse first<T>(items: [T]) -> T {
    return items[1]
}

pub reuse last<T>(items: [T]) -> T {
    return items[items.length]
}

/// Last element, removing it. `fail` on an empty list.
pub reuse pop<T>(items: [T]) {
    when items.length == 0 { fail "pop from an empty list" }
    setc target = items
    set value = target[target.length]
    remove target[target.length]
    return value
}

/// First element, removing it (the queue operation).
pub reuse shift<T>(items: [T]) {
    when items.length == 0 { fail "shift from an empty list" }
    setc target = items
    set value = target[1]
    remove target[1]
    return value
}

/// Insert `value` so that it ends up at 1-based `index`.
pub reuse insert_at<T>(items: [T], index: int, value: T) -> int {
    setc target = items
    set last_index = target.length
    insert target = target[last_index]
    setc i = target.length - 1
    loop {
        while i >= index {
            target[i + 1] = target[i]
            i = i - 1
        }
    }
    target[index] = value
    return target.length
}

pub reuse remove_at<T>(items: [T], index: int) {
    setc target = items
    when index < 1 { fail "index out of range" }
    when index > target.length { fail "index out of range" }
    remove target[index]
    return target.length
}

pub reuse clear<T>(items: [T]) -> int {
    setc target = items
    loop {
        while target.length > 0 {
            remove target[target.length]
        }
    }
    return 0
}

pub reuse index_of<T>(items: [T], value: T) -> int {
    setc i = 1
    setc found = -1
    loop {
        while i <= items.length {
            when items[i] == value { found = i }
            i = i + 1
        }
    }
    return found
}

pub reuse contains<T>(items: [T], value: T) -> bool {
    return index_of(items, value) > 0
}

/// Element at `index`, or `fallback` when the index is out of range.
pub reuse get_or<T>(items: [T], index: int, fallback: T) -> T {
    when index < 1 { return fallback }
    when index > items.length { return fallback }
    return items[index]
}

pub reuse copy<T>(items: [T]) -> [T] {
    setc out = []
    setc i = 1
    loop {
        while i <= items.length {
            insert out = items[i]
            i = i + 1
        }
    }
    return out
}

/// A shallow copy with the elements reversed.
pub reuse reversed<T>(items: [T]) -> [T] {
    setc out = []
    setc i = items.length
    loop {
        while i >= 1 {
            insert out = items[i]
            i = i - 1
        }
    }
    return out
}

pub reuse reverse_in_place<T>(items: [T]) -> [T] {
    setc target = items
    setc i = 1
    setc j = target.length
    loop {
        while i < j {
            set a = target[i]
            set b = target[j]
            target[i] = b
            target[j] = a
            i = i + 1
            j = j - 1
        }
    }
    return target
}

pub reuse concat<T>(left: [T], right: [T]) -> [T] {
    setc out = copy(left)
    extend(out, right)
    return out
}

/// Elements `from..to` (1-based, inclusive).
pub reuse slice<T>(items: [T], from: int, to: int) -> [T] {
    setc out = []
    setc i = from
    loop {
        while i <= to {
            when i >= 1 {
                when i <= items.length { insert out = items[i] }
            }
            i = i + 1
        }
    }
    return out
}

/// Remove duplicates, keeping the first occurrence of each value.
pub reuse dedupe<T>(items: [T]) -> [T] {
    setc out = []
    setc i = 1
    loop {
        while i <= items.length {
            when contains(out, items[i]) == off { insert out = items[i] }
            i = i + 1
        }
    }
    return out
}

// ------------------------------------------------------------------- sorting

/// Insertion sort over an int array, in place, ascending.
pub reuse sort_ints(items: [int]) -> [int] {
    setc target = items
    setc i = 2
    loop {
        while i <= target.length {
            setc value = target[i]
            setc j = i - 1
            setc going = on
            loop {
                while going {
                    when j >= 1 {
                        when target[j] > value {
                            target[j + 1] = target[j]
                            j = j - 1
                        }
                        anyelse { going = off }
                    }
                    anyelse { going = off }
                }
            }
            target[j + 1] = value
            i = i + 1
        }
    }
    return target
}

pub reuse sort_doubles(items: [double]) -> [double] {
    setc target = items
    setc i = 2
    loop {
        while i <= target.length {
            setc value = target[i]
            setc j = i - 1
            setc going = on
            loop {
                while going {
                    when j >= 1 {
                        when target[j] > value {
                            target[j + 1] = target[j]
                            j = j - 1
                        }
                        anyelse { going = off }
                    }
                    anyelse { going = off }
                }
            }
            target[j + 1] = value
            i = i + 1
        }
    }
    return target
}

pub reuse sort_strings(items: [string]) -> [string] {
    setc target = items
    setc i = 2
    loop {
        while i <= target.length {
            setc value = target[i]
            setc j = i - 1
            setc going = on
            loop {
                while going {
                    when j >= 1 {
                        when make.string.compare(target[j], value) > 0 {
                            target[j + 1] = target[j]
                            j = j - 1
                        }
                        anyelse { going = off }
                    }
                    anyelse { going = off }
                }
            }
            target[j + 1] = value
            i = i + 1
        }
    }
    return target
}

pub reuse is_sorted_ints(items: [int]) -> bool {
    setc ok = on
    setc i = 2
    loop {
        while i <= items.length {
            when items[i - 1] > items[i] { ok = off }
            i = i + 1
        }
    }
    return ok
}

/// 1-based index of `value` in an ascending int array, or -1.
pub reuse binary_search_int(sorted: [int], value: int) -> int {
    setc low = 1
    setc high = sorted.length
    setc found = -1
    setc going = on
    loop {
        while going {
            when low > high { going = off }
            anyelse {
                set mid = (low + high) / 2
                when sorted[mid] == value {
                    found = mid
                    going = off
                }
                when sorted[mid] < value { low = mid + 1 }
                when sorted[mid] > value { high = mid - 1 }
            }
        }
    }
    return found
}

pub reuse sum_ints(items: [int]) -> int {
    setc total = 0
    setc i = 1
    loop {
        while i <= items.length {
            total = total + items[i]
            i = i + 1
        }
    }
    return total
}

pub reuse min_int(items: [int]) {
    when items.length == 0 { fail "min of an empty list" }
    setc best = items[1]
    setc i = 2
    loop {
        while i <= items.length {
            when items[i] < best { best = items[i] }
            i = i + 1
        }
    }
    return best
}

pub reuse max_int(items: [int]) {
    when items.length == 0 { fail "max of an empty list" }
    setc best = items[1]
    setc i = 2
    loop {
        while i <= items.length {
            when items[i] > best { best = items[i] }
            i = i + 1
        }
    }
    return best
}

pub reuse average(items: [int]) -> double {
    when items.length == 0 { return 0.0 }
    return @to_double(sum_ints(items)) / @to_double(items.length)
}

// ---------------------------------------------------------------- typed maps

/// A string-keyed map with string values: insertion sorted by first write,
/// linear lookup. Small maps are the common case in configuration and JSON
/// work, and a linear scan over an array is both fast and predictable there.
pub struct StringMap {
    keys: [string]
    values: [string]
    count: int
}

pub reuse string_map() -> StringMap {
    return StringMap { keys = [], values = [], count = 0 }
}

pub reuse string_map_index(m: StringMap, key: string) -> int {
    setc i = 1
    setc found = -1
    loop {
        while i <= m.count {
            when m.keys[i] == key { found = i }
            i = i + 1
        }
    }
    return found
}

impl StringMap {
    /// Insert or replace. Returns the number of entries afterwards.
    reuse put(self, key: string, value: string) -> int {
        setc s = self
        setc keys = s.keys
        setc values = s.values
        set at = string_map_index(s, key)
        when at > 0 {
            values[at] = value
        }
        anyelse {
            insert keys = key
            insert values = value
            s.count = s.count + 1
        }
        return s.count
    }

    reuse get(self, key: string) {
        set at = string_map_index(self, key)
        when at < 0 { fail "key not found" }
        return self.values[at]
    }

    reuse get_or(self, key: string, fallback: string) -> string {
        set at = string_map_index(self, key)
        when at < 0 { return fallback }
        return self.values[at]
    }

    reuse has(self, key: string) -> bool {
        return string_map_index(self, key) > 0
    }

    reuse remove_key(self, key: string) -> bool {
        set at = string_map_index(self, key)
        when at < 0 { return off }
        setc s = self
        setc keys = s.keys
        setc values = s.values
        remove keys[at]
        remove values[at]
        s.count = s.count - 1
        return on
    }

    reuse size(self) -> int { return self.count }

    reuse is_empty(self) -> bool { return self.count == 0 }

    reuse key_at(self, index: int) -> string { return self.keys[index] }

    reuse value_at(self, index: int) -> string { return self.values[index] }

    reuse clear(self) {
        setc s = self
        setc keys = s.keys
        setc values = s.values
        setc going = on
        loop {
            while going {
                when keys.length > 0 {
                    remove keys[keys.length]
                    remove values[values.length]
                }
                anyelse { going = off }
            }
        }
        s.count = 0
    }
}

/// An int-keyed map with int values.
pub struct IntMap {
    keys: [int]
    values: [int]
    count: int
}

pub reuse int_map() -> IntMap {
    return IntMap { keys = [], values = [], count = 0 }
}

pub reuse int_map_index(m: IntMap, key: int) -> int {
    setc i = 1
    setc found = -1
    loop {
        while i <= m.count {
            when m.keys[i] == key { found = i }
            i = i + 1
        }
    }
    return found
}

impl IntMap {
    reuse put(self, key: int, value: int) -> int {
        setc s = self
        setc keys = s.keys
        setc values = s.values
        set at = int_map_index(s, key)
        when at > 0 {
            values[at] = value
        }
        anyelse {
            insert keys = key
            insert values = value
            s.count = s.count + 1
        }
        return s.count
    }

    reuse get(self, key: int) {
        set at = int_map_index(self, key)
        when at < 0 { fail "key not found" }
        return self.values[at]
    }

    /// Lookup with a value for the missing case: `m.get_or(key, 0)`.
    reuse get_or(self, key: int, fallback: int) -> int {
        set at = int_map_index(self, key)
        when at < 0 { return fallback }
        return self.values[at]
    }

    reuse has(self, key: int) -> bool {
        return int_map_index(self, key) > 0
    }

    /// Increment the counter stored under `key`, starting from 0.
    reuse bump(self, key: int, by: int) -> int {
        set current = self.get_or(key, 0)
        set next = current + by
        self.put(key, next)
        return next
    }

    reuse size(self) -> int { return self.count }

    reuse key_at(self, index: int) -> int { return self.keys[index] }

    reuse value_at(self, index: int) -> int { return self.values[index] }
}

// ------------------------------------------------------------- generic pairs

/// 0-based slot of `key` in a pair of parallel arrays, or -1.
pub reuse pair_index<T>(keys: [T], key: T) -> int {
    setc i = 1
    setc found = -1
    loop {
        while i <= keys.length {
            when keys[i] == key { found = i }
            i = i + 1
        }
    }
    return found
}

/// Insert or replace in a pair of parallel arrays; returns the slot used.
pub reuse pair_put<T, U>(keys: [T], values: [U], key: T, value: U) -> int {
    setc key_list = keys
    setc value_list = values
    set at = pair_index(key_list, key)
    when at > 0 {
        value_list[at] = value
        return at
    }
    insert key_list = key
    insert value_list = value
    return key_list.length
}

/// Read a value from a pair of parallel arrays; `fail` when missing.
pub reuse pair_get<T, U>(keys: [T], values: [U], key: T) {
    set at = pair_index(keys, key)
    when at < 0 { fail "key not found" }
    return values[at]
}

pub reuse pair_get_or<T, U>(keys: [T], values: [U], key: T, fallback: U) -> U {
    set at = pair_index(keys, key)
    when at < 0 { return fallback }
    return values[at]
}

// --------------------------------------------------------------------- sets

/// Add `value` unless it is already present. Returns `on` when it was added.
pub reuse set_add<T>(items: [T], value: T) -> bool {
    when contains(items, value) { return off }
    push(items, value)
    return on
}

pub reuse set_remove<T>(items: [T], value: T) -> bool {
    set at = index_of(items, value)
    when at < 0 { return off }
    setc target = items
    remove target[at]
    return on
}

pub reuse set_union<T>(left: [T], right: [T]) -> [T] {
    setc out = dedupe(left)
    setc i = 1
    loop {
        while i <= right.length {
            when contains(out, right[i]) == off { insert out = right[i] }
            i = i + 1
        }
    }
    return out
}

pub reuse set_intersection<T>(left: [T], right: [T]) -> [T] {
    setc out = []
    setc i = 1
    loop {
        while i <= left.length {
            when contains(right, left[i]) { insert out = left[i] }
            i = i + 1
        }
    }
    return dedupe(out)
}

pub reuse set_difference<T>(left: [T], right: [T]) -> [T] {
    setc out = []
    setc i = 1
    loop {
        while i <= left.length {
            when contains(right, left[i]) == off { insert out = left[i] }
            i = i + 1
        }
    }
    return dedupe(out)
}

// ---------------------------------------------------------- stacks & queues

/// A stack is an array used from the end; a queue is an array used from the
/// front. Both are thin wrappers so the intent is visible at the call site.
pub reuse stack_push<T>(stack: [T], value: T) -> [T] {
    push(stack, value)
    return stack
}

pub reuse stack_pop<T>(stack: [T]) {
    return pop(stack)?
}

pub reuse stack_peek<T>(stack: [T]) -> T {
    return last(stack)
}

pub reuse queue_push<T>(queue: [T], value: T) -> [T] {
    push(queue, value)
    return queue
}

pub reuse queue_pop<T>(queue: [T]) {
    return shift(queue)?
}

pub reuse queue_peek<T>(queue: [T]) -> T {
    return first(queue)
}
