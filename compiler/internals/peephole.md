# Peephole rules and encoding

The peephole optimizer is defined once in `src/compiler/peephole.cc` and
`src/compiler/peephole-patterns.h`.  The host compiler runs the rules on its
`codew` IR.  The native compiler links generated rule tables and applies the
same patterns to the byte IR.

## Rule phases

The rule set is split into phases so that later rules see the output of
earlier ones:

1. `expand-push`
2. `expand-number`
3. `mc-pre`
4. `label-target`
5. `iochn`
6. `main`
7. `print-char`
8. `shorten-number`
9. `fold-push`
10. `fold-saddr`

The host runs `expand-push` and `expand-number` first, then repeats
`mc-pre`/`label-target`/`iochn`/`main` to a fixed point, then runs the
remaining phases.  The native compiler runs the same phases in order and
restarts the `mc-pre`..`main` group when it changed.

## Rule table format

`build/gen/atari-*/mc-rules.asm` is generated from the host rules.  Rules are
sorted by their first token.  `mc_rule_buckets` is a sparse, token-sorted
table of three-byte entries (token, bucket low, bucket high).  The generated
`mc_rule_page_start` table maps `token >> 4` to the byte offset of the first
bucket for that page; the native matcher scans the short per-page list.  A
bucket's rules end where the next bucket starts; the final sentinel entry
points at `mc_rule_end`.

Each rule starts with a header byte:

```text
bits 0..4   bytes after the header (1..31)
bit 5       action follows
bit 6       guard follows
bit 7       main-phase rule
```

The header is followed by:

- the guard address minus one, if bit 6 is set (RTS dispatch);
- the action address minus one, if bit 5 is set;
- the phase number, for non-main rules;
- the pattern bytes after the first literal token;
- the replacement bytes, when the rule has no action.

The first pattern token is implicit in the bucket, so it is not repeated in
the rule body.  `mc_rule_count`, `mc_phase_count`, and
`mc_rule_bucket_count` are generated next to the table.

## Pattern opcodes

Pattern bytes below 192 are literal token IDs.  The rest are:

```text
192  MATCH_END
193  MATCH_C       + slot
194  MATCH_B       + slot
195  MATCH_B_ANY   + slot
196  MATCH_L       + slot
197  MATCH_L_MARK  + slot
198  MATCH_S       + slot
199  MATCH_SPAN    + terminator token + slot
200..207  MATCH_V slot 0..7   (no slot byte)
208..215  MATCH_W slot 0..7   (no slot byte)
216..218  MATCH_L slot 0..2   (no slot byte)
```

`MATCH_V` and `MATCH_W` are the hottest capture operators, and all their
slots fit in 0..7, so the generator always emits one compact opcode instead
of the operator plus slot pair.  `MATCH_L` compacts slots 0..2; other slots
keep the `MATCH_L` plus slot encoding.  The matcher derives the compact slot
from the low three table-index bits.  The native generator encodes `%W`
captures like `%w`.  Rules using `%a` are host-only, so there is no
`MATCH_ANY` opcode in the native table.

The native matcher has eight capture slots.  `MATCH_SPAN` scans forward to the
terminator token and rejects a span that is empty or contains a label, END,
POKE, DPOKE, BYTE_POKE, or NUM_POKE token.  Rules using `%a` and most `%s`
captures are host-only, as are the two `main` rules that match
`CJUMP`/`CNJUMP` followed by `JUMP` and a label; the generated native table
omits them (`mc_native_rule_unsupported` in `peephole.cc`).  The only `%s` rule
kept is the third `print-char` rule.  As every `%a` rule is omitted, the
`MATCH_ANY` opcode is never present in the native tables.

## Replacement encoding

Replacement bytes below 192 are literal token IDs, except for numeric
literals (`#n` in a rule), which are emitted as two raw bytes, low byte first.
The capture opcodes are:

```text
206  REPL_W    + slot   emit the captured 16-bit word
207  REPL_B    + slot   emit the captured byte
208  REPL_RAW  + slot   emit the captured item or bytes
```

Rules with an action do not store replacement bytes.  The action handler
builds the replacement from the matched captures and the FOR/state tables.

## Guards and actions

The host rule definitions carry an optional guard and an optional action.
Both are identified by their rule position in the generated table.  The native
compiler dispatches guards and actions through the generated address arrays;
the host calls the same logic through C++ functions.

Guards run before actions.  A failed guard leaves the walker and the
print-color/channel tracking state unchanged.  Actions may build a replacement,
move IR bytes, add or retarget label operands, or keep the matched range.

## Rewriting the IR

The native optimizer works in place.  A rewrite replaces `[begin, end)` with a
new byte sequence.  When the length changes, the tail moves by the signed
delta and label target offsets at or after the old end are adjusted.  The
reference table is rebuilt from the IR after the peephole, so moving, dropping,
or duplicating a label operand does not require a separate patch-offset update.

The matcher restarts from the first IR item after a successful rewrite.  This
keeps label and reference handling simple and reaches the same fixed point as
the host engine.

## Host debugging and conformance

- `FASTBASIC_PEEPHOLE_DEBUG=1` prints each rule, each match, and each
  successful rewrite.
- `FASTBASIC_PEEPHOLE_PHASE2=1` and `FASTBASIC_PEEPHOLE_PHASE3=1` restrict the
  host to the reduced 6502 matcher subsets for conformance work.
- `FASTBASIC_MC_FULL_FOR=1` makes the host rule-dump path run the full MC
  passes.
- `make peephole-coverage` checks that the test sources reach every host rule.
- `make check-mc-peep-simple` compares the native and host token streams.
