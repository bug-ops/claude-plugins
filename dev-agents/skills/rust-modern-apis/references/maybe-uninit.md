# MaybeUninit APIs

## Context

`MaybeUninit<T>` is Rust's safe tool for expressing "memory that exists but isn't initialized." It's the foundation for avoiding UB when doing manual memory management — writing before reading, handling partially-initialized arrays, implementing custom allocators, FFI boundaries.

1.93 stabilized several slice operations that make working with arrays of `MaybeUninit<T>` much less painful.

## `<[MaybeUninit<T>]>::assume_init_drop()` — 1.93

**Runs `Drop::drop` on every element, treating them as initialized.**

```rust
let mut buf: [MaybeUninit<String>; 5] = [const { MaybeUninit::uninit() }; 5];
// Initialize all 5 elements...
for slot in &mut buf {
    slot.write("hello".to_string());
}
// Clean up — drops all 5 Strings
unsafe { buf.as_mut_slice().assume_init_drop() };
```

Requires `unsafe` (caller promises all elements are actually initialized).

## `<[MaybeUninit<T>]>::assume_init_ref()` / `assume_init_mut()` — 1.93

**View the uninit slice as an initialized slice.** Transmute-like, but without raw pointers.

```rust
let mut buf: [MaybeUninit<u8>; 4] = [MaybeUninit::uninit(); 4];
buf[0].write(1);
buf[1].write(2);
buf[2].write(3);
buf[3].write(4);

let initialized: &[u8] = unsafe { buf.as_slice().assume_init_ref() };
assert_eq!(initialized, &[1, 2, 3, 4]);
```

Caller must ensure all elements are initialized. UB otherwise.

## `<[MaybeUninit<T>]>::write_copy_of_slice(&[T]) -> &mut [T]` — 1.93

**Bulk-initialize from a `Copy` source slice, return the initialized slice.**

```rust
let mut buf: [MaybeUninit<u8>; 4] = [MaybeUninit::uninit(); 4];
let src: &[u8] = b"abcd";
let written: &mut [u8] = buf.write_copy_of_slice(src);
assert_eq!(written, b"abcd");
```

Panics if lengths don't match. Safe — no `unsafe` needed, because `Copy` means there's no drop to worry about and all bytes are valid.

**Replaces:** manual loops + `ptr::copy_nonoverlapping` + `assume_init`.

## `<[MaybeUninit<T>]>::write_clone_of_slice(&[T]) -> &mut [T]` — 1.93

**Same as `write_copy_of_slice` but for `T: Clone` (non-Copy).**

```rust
let mut buf: [MaybeUninit<String>; 2] = [
    MaybeUninit::uninit(),
    MaybeUninit::uninit(),
];
let src = ["hello".to_string(), "world".to_string()];
let written: &mut [String] = buf.write_clone_of_slice(&src);
```

Handles panic safety correctly: if `Clone::clone` panics mid-loop, already-cloned elements are dropped before propagating. Manual implementations almost always get this wrong.

**This is a meaningful safety improvement** for custom collection implementations, growable buffers, ring buffers, etc. It replaces hand-written code that's historically been a source of UB bugs in the ecosystem.

## `Box::new_zeroed` / `Rc::new_zeroed` / `Arc::new_zeroed` — 1.92

## `Box::new_zeroed_slice` / `Rc::new_zeroed_slice` / `Arc::new_zeroed_slice` — 1.92

Covered in detail in [sync.md](sync.md). Summary here:

```rust
// Allocate large zero-initialized buffer directly on heap — no stack bounce
let buf: Box<[u8]> = Box::new_zeroed_slice(1_000_000);
let buf: Box<[u8]> = unsafe { buf.assume_init() };
```

Particularly useful for ML/tensor code where you need large zeroed buffers and want to avoid `vec![0.0; N].into_boxed_slice()` (which round-trips through `Vec` first).

## `MaybeUninit` representation — 1.92 (documentation clarification)

1.92 documented the exact representation of `MaybeUninit<T>`:

- Same size and alignment as `T`.
- Safe to transmute `&[MaybeUninit<T>; N]` ↔ `&[T; N]` IF all elements are initialized (though `assume_init_ref` is the blessed way).

No API change, but closes a spec gap. If you're reading crate code that transmutes arrays of `MaybeUninit`, the soundness is now officially blessed rather than "clearly intended."

## Layout from raw pointers — `size_of_val_raw` / `align_of_val_raw` / `Layout::for_value_raw` — 1.99

**Query size/alignment through a raw pointer — no reference needed.**

```rust
// Before — materializing &*ptr just to measure asserts validity/aliasing to the model
let size = std::mem::size_of_val(unsafe { &*ptr });

// After (1.99+) — stays in raw-pointer land
let size = unsafe { core::mem::size_of_val_raw(ptr) };
let layout = unsafe { core::alloc::Layout::for_value_raw(ptr) };
```

All three are `unsafe` (for unsized tails the metadata must be valid), but they avoid creating an intermediate `&T` — which matters for possibly-dangling or not-yet-initialized allocations in custom allocators, `Drop` glue, and vtable-driven deallocation of `dyn Trait` pointers. For ordinary sized `T` behind a healthy reference, plain `size_of_val`/`Layout::for_value` remain correct and safe.

## `core::mem::conjure_zst` — 1.100

**The dedicated way to materialize a value of a zero-sized type.**

```rust
// Before — ad-hoc spellings that neither state the intent nor check the size
let f: F = unsafe { MaybeUninit::uninit().assume_init() };
let f: F = unsafe { std::mem::zeroed() };
let f: F = unsafe { std::mem::transmute_copy(&()) };

// After (1.100+)
let f: F = unsafe { std::mem::conjure_zst::<F>() };
```

`pub const unsafe fn conjure_zst<T>() -> T`. It panics if `size_of::<T>() != 0`, so a wrong assumption fails loudly instead of producing garbage. Classic use: a monomorphized FFI trampoline that calls a capture-less closure type `F` without storing a value of it.

Still `unsafe`, for two reasons: `T` must be inhabited (never `!` or an empty enum), and conjuring must not break the type's *safety* invariant. Zero-sized proof tokens — PyO3's `Python<'py>` for the GIL, branded lifetimes, capability markers — are exactly the types that must not be conjured. Only use it when an `F` value provably existed (for example, the function is only reachable after one was passed in).

## `UnsafeCell::replace` / `as_ref_unchecked` / `as_mut_unchecked` — 1.100

**Named accessors instead of dereferencing `cell.get()` by hand.**

```rust
// Before
let old = unsafe { std::ptr::replace(cell.get(), new) };
let r: &T = unsafe { &*cell.get() };
let m: &mut T = unsafe { &mut *cell.get() };

// After (1.100+)
let old = unsafe { cell.replace(new) };
let r: &T = unsafe { cell.as_ref_unchecked() };
let m: &mut T = unsafe { cell.as_mut_unchecked() };
```

All three are `const unsafe fn` taking `&self`; the aliasing obligations are unchanged (no live `&mut` while reading, no other reference while writing, no data races). They mirror the raw-pointer `as_ref_unchecked` / `as_mut_unchecked` from 1.95 and make each `unsafe` site say what it does. Relevant only when implementing a cell, lock, or lock-free structure.

## Pointer `try_cast_aligned` / `cast_slice` — 1.101

**Checked pointer casts and pointer-to-slice conversion as methods on `*const T`, `*mut T`, and `NonNull<T>`.**

```rust
// Before
let words = if p.cast::<u32>().is_aligned() { Some(p.cast::<u32>()) } else { None };
let raw = std::ptr::slice_from_raw_parts(p, len);
let nn = NonNull::slice_from_raw_parts(start, len);

// After (1.101+)
let words: Option<*const u32> = p.try_cast_aligned::<u32>();
let raw: *const [u8] = p.cast_slice(len);
let nn: NonNull<[u8]> = start.cast_slice(len);
```

All are safe to call; only the later dereference is `unsafe`. `try_cast_aligned` checks alignment only — not size, provenance, or bit validity — and is not `const`. `cast_slice` is `const` and takes the length in elements, not bytes. For plain-data byte casts, `bytemuck` / `zerocopy` remain the safe choice.

## When to use MaybeUninit at all

- **Custom collections** where you grow capacity before filling (similar to `Vec`'s internal layout).
- **FFI** where a C function fills a buffer and returns the count written.
- **Performance-critical code** where eliminating the default-initialization pass matters (huge buffers, ML workloads).

For everyday code with `unsafe_code = "deny"`, you generally don't use `MaybeUninit` directly — these methods are escape hatches for the few `unsafe` blocks you do need.

## Relation to `Vec::spare_capacity_mut()` (preexisting)

`Vec::spare_capacity_mut() -> &mut [MaybeUninit<T>]` has been stable for a while. The new write methods above work directly on that slice, making the "fill spare capacity" pattern much cleaner:

```rust
let mut v: Vec<u8> = Vec::with_capacity(1024);
let spare = v.spare_capacity_mut();
let src: &[u8] = read_bytes();
let written = spare.write_copy_of_slice(&src[..spare.len()]);
unsafe { v.set_len(written.len()) };
```
