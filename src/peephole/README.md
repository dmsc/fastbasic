# Peephole rule definitions

This directory contains the rules used by the FastBasic peephole optimizer.
The same files drive the host compiler and the generated rule tables used by
the Atari machine-code compiler.

## Loading

Target files select the files to load, next to the existing `syntax` entries:

```text
peephole     peephole.def
peephole-mc  peephole.def
```

The host compiler resolves names through the `-peephole-path` search path.
The packaged compiler also looks in its own `peephole/` directory.

`#@if NAME` / `#@endif` preprocessing is available.  `MC` is defined for the
machine-code compiler and `BYTECODE` is defined for the bytecode compiler.
Do not put directive-looking text such as `#@if` inside comments.

## Rule syntax

```text
phase main

# Static replacement
rule TOK_CHR TOK_PRINT_STR
  => TOK_PUT

# Static replacement with a guard expression
rule TOK_NUM %w:x TOK_VAR_STORE %v:v
  => TOK_VAR_STORE_0 $v
  when x == 0

# Replacement computed by a named handler
rule TOK_NUM %w:x TOK_NEG
  action action_neg

# Host-only rule
rule TOK_CSTRING %s:s TOK_PRINT_STR
  action host_action_print_char_2
  native no
```

Attributes:

- `=> replacement` — static token replacement.  `$name`, `$name:w`,
  `$name:b` and `#123` are supported.  A raw `$name` for a `%e` span
  capture copies all tokens in the span.
- `action name` — call a named host action.  The same name is also used for
  the native action, so it must match a native action label unless the rule
  has `native no`.
- `guard name` — call a named host guard.  The same name is also used for
  the native guard, so it must match a native guard label unless the rule has
  `native no`.
- `when <capture> <op> <value>` — a simple guard expression.  Supported
  operators are `==`, `!=`, `<`, `<=`, `>` and `>=`; `<value>` can be an
  integer or another capture.  Comparisons can be combined with `and` and
  `or`, for example `when x >= 0 and x <= 255`.  Common word, variable and
  label comparisons, ranges, and a few two-term combinations are mapped to
  native guards automatically.  Other expressions require `native no` or
  `native auto`, or a named shared guard instead.
- `native no` — keep the rule in the host compiler but omit it from the
  Atari rule table.
- `native auto` — allow the rule to become host-only automatically when its
  guard expression has no native counterpart.  The default is `native yes`.

Rule order inside a phase is significant.  `phase` names and their order are
fixed in the compiler.

## Pattern syntax

Patterns use the same syntax as before:

- `TOK_*` — a literal token.
- `%w:name` — a word operand.
- `%W:name` — a word or word-symbol operand.
- `%c:name` — a word operand in the range 0..255.
- `%b:name` — a byte operand.
- `%B:name` — a byte or byte-symbol operand.  The native compiler has no
  byte-symbol operands: its IR resolves symbols before peephole, and the
  `expand-number` phase turns every `TOK_BYTE` value into `TOK_NUM` before
  `main`.  Rules that match symbolic `TOK_BYTE` operands are therefore
  host-only.
- `%K:name` — a byte operand whose value is the named byte symbol/constant
  (for example `%K:PRINT_COLOR`).  The host matches the symbolic operand name;
  the native rule table embeds the symbol value, resolved by the assembler.
- `%v:name` — a variable number.
- `%l:name` — a label operand.
- `%L:name` — a label definition.
- `%s:name` — a string.
- `%a:name` — any single item, host-only in the native compiler.
- `%e:name:TOK_TERM` — a span up to a terminator token.

## Native handlers

Native action and guard labels are defined in `src/mc-peep.asm`.  Action and
guard names are shared by the host and native compiler, so they must match
native labels unless the rule is marked `native no`.  The native matcher has
these limits:

- the rule must start with a literal token;
- the complete rule must fit in 31 bytes;
- `%a` and most `%s` patterns are not supported;
- every used native guard/action must exist.

## Adding a rule

1. Add the rule under the correct phase.
2. If it is a plain replacement, no C++ change is needed.
3. If it needs a new computed action or guard, add a host handler in
   `src/compiler/peephole-handlers.cc` and, if the native compiler should use
   it, a matching label in `src/mc-peep.asm`.
4. Run `make` to regenerate the Atari rule tables for `fbc`/`fbci`.
5. Run `make peephole-report` to check for duplicate, shadowed, or
   native-unsupported rules.
6. Run `make test`.

Most handlers are slot-based, so capture names are local to a rule.  Complex
handlers still cover span rewrites, POKE address forms, FOR setup, color and
I/O channel state, string printing, and label retargeting.  New simple
actions or guards should use the shared slot-based helpers; add a dedicated
native label only when the transformation needs state or a special rewrite.

Run `make peephole-coverage` to check that every rule is still reached by the
test suite.
