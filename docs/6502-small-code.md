# Writing small 6502 code for the FastBasic compilers

This is a working checklist for the MC compiler, XEX writer, and runtime.
Measure before and after; a change is only an optimization if it reduces the
relevant map or XEX and all tests stay green.

## Measure the right thing

- Use `build/bin/fbcimc.map` / `fbcmc.map` for `CODE`, `MCGEN`, `BSS`, and
  `HEAP`.
- Use the generated XEX size for output-side changes.
- A helper that saves compiler bytes but grows every generated program is not
  automatically a win.
- Keep old binaries or commit hashes available for byte comparisons.

## Prefer the existing runtime

- `JSR` to a shared runtime routine is three bytes plus the routine; duplicating
  the routine in several call sites is usually larger.
- Conversely, a two- or three-instruction sequence used once is smaller inline
  than a call and a routine.
- Reuse `putc`, `EXE_PRINT_STR`, `EXE_INT_STR`, `EXE_CLOSE`, `move_dwn`, and
  the arithmetic handlers rather than adding near-copies.
- Error paths may share messages and formatting code; they do not need to be
  fast.

## Use zero page and short addressing

- Put hot pointers, counters, and flags in zero page.  `(zp),y` is two bytes;
  `(abs),y` is three.
- A zero-page load/store is two bytes; an absolute one is three.
- Keep related fields contiguous and use `X` or `Y` as the index instead of
  recomputing a 16-bit address.
- Declare custom zero-page segments as `zeropage` in ca65, otherwise local
  references can assemble as absolute.

## Pointer arithmetic

- Incrementing a 16-bit pointer:

  ```asm
          inc     ptr
          bne     :+
          inc     ptr+1
  :
  ```

  is smaller than a full `clc`/`adc` sequence when the increment is one.
- For a decrement:

  ```asm
          lda     ptr
          bne     :+
          dec     ptr+1
  :       dec     ptr
  ```

  or use `dec ptr` / `bne` with a borrow path, depending on the surrounding
  carry invariant.
- A 16-bit add of a constant can use the carry chain directly; do not reload
  the low byte twice.
- Use `Y` as an additive index when part of the address is already in a
  pointer.  A pointer holding `base + 2*n` with `Y = n` addresses `base + 3*n`
  without a second 16-bit addition.

## Counters and loops

- Use 8-bit counters when the maximum is below 256.  Use a page counter plus
  a `Y` counter for 16-bit lengths.
- `DEY`/`BNE` is smaller than `DEC`/`BNE` on memory and usually faster.
- `DEY`/`BPL` handles 128..1 without a separate compare.
- Prefer `LDX #N` / `DEX` / `BNE` when X is already free; do not save and
  restore a register just to use a loop counter.
- A loop that copies `mc_xex_left` bytes can decrement a 16-bit count with:

  ```asm
          lda     left
          bne     :+
          dec     left+1
  :       dec     left
  ```

  and test `left|left+1` once per iteration.

## Branches and layout

- Short branches are two bytes and have a ±127 range.  Order code so hot
  branches stay short; move cold error paths out of line.
- A trampoline or inverted branch can be smaller than a long branch plus
  padding.
- Use `BIT` to skip a one- or two-byte instruction without a branch:

  ```asm
          .byte   $2C      ; BIT abs, skips the next two bytes
  ```

  This is useful for shared tails, but document the trick.
- Fall through to shared tails rather than jumping to them.
- `RTS` dispatch: push the target high byte, then the low byte, and store
  `target - 1` in the table because `RTS` increments the pulled address.

## Returns and register conventions

- Return small values in `A`/`X`; avoid a memory round trip when the caller
  immediately stores or compares.
- If a routine returns a pointer in `AX`, audit every caller for live `X`
  and `Y`.
- Preserve `A` across a return-address pop with `tay ... tya` if the result
  must survive.
- Use `C` as a boolean result when the caller immediately branches; otherwise
  normalize to `A=0/1`/`X=0`.

## Comparisons and carries

- A high-first 16-bit compare can be compact:

  ```asm
          cpx     prev_hi
          sbc     prev_lo
  ```

  Store fields in the order that makes the carry invariant work, and document
  it.
- A low-first compare can use `CPX current_low` followed by `SBC current_high`
  when `X/A` hold the previous low/high bytes.
- Do not reload a value just to set flags; keep the flag-producing instruction
  next to the branch.

## Tables instead of compare chains

- Dense opcode ranges and token classes are good table-dispatch candidates.
- Use a table of 16-bit targets and an `RTS` trampoline for many cases; use a
  byte table when the target fits in a page.
- A table lookup costs a few bytes but removes repeated compares; measure the
  break-even point.
- Trust generator bounds, but include an explicit invalid-entry target.

## Data and constants

- A byte table is smaller than code that computes the same values.
- Reuse a constant table for several call sites; put it in `MCTABL`/`MCTABH`
  or another read-only segment when appropriate.
- `.byte` sequences are cheaper than `LDA`/`STA` pairs for initialization.
- Avoid storing a constant in memory only to load it once; load it directly
  or fold it into the instruction.

## The XEX writer pattern

- Write chunk headers from a small 4-byte table and one shared loop rather
  than repeating four `LDA`/`JSR putc` pairs at every call site.
- After the first `$FF/$FF`, subsequent headers are bare four-byte
  start/end pairs.
- Patch the runtime image once before copying; do not compare every byte
  against a list of patch addresses during the copy.
- A direct constant-length loop is smaller than setting up a generic
  pointer/count helper when the length is tiny (for example the 15-byte
  interpreter chunk).

## Documentation and assertions

- Document non-obvious carry, field-order, and overlay invariants next to the
  code.
- Add `.assert` checks for segment order, overlay bounds, and page alignment.
- Add a unit/regression test for every boundary: zero, one, 127/128, 255/256,
  page crossing, and maximum size.
- If a compact trick is hard to explain, it probably needs a comment and a
  focused test, not removal.

## Anti-patterns

- Duplicating a large routine because the call setup is slightly awkward.
- Saving and restoring all registers in a helper that only clobbers one.
- Using absolute addressing inside a zero-page segment.
- Recomputing a pointer after every byte instead of incrementing it.
- Adding a new general helper for two call sites and a five-byte body.
- Optimizing an error path that runs once.
