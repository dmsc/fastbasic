# Atari-hosted MC compiler: design and plan

Status: proposed design record.  Supersedes the "No peephole on the Atari"
assumption in `MC-CODEGEN-PLAN.md` Stage 7.

Goal: let the Atari-hosted command-line compilers (`fbc.xex`, `fbci.xex`)
compile BASIC to native 6502 code and write a standalone XEX, using the same
MC backend and optimization behaviour as the cross compiler `fastbasic -mc`.

Non-goals for the first version:

- no MC in the IDE (`fb.xex`/`fbi.xex` stays bytecode permanently);
- no ROM, cartridge or Atari 5200 MC output (Stage 8);
- no custom-assembly linking on the Atari;
- floating point can be a later phase; integer MC comes first.

## 1. Verified constraints

- `fbc.xex` is about 8.1 KB and `fbci.xex` about 6.5 KB; the command-line
  compiler has roughly 40 KB of main memory available after its own runtime.
- The Atari compiler currently produces bytecode in a single buffer
  (`MemStart`/`MemEnd`/`NewPtr`) and writes a pre-linked bytecode runtime
  header plus the compiled bytes.  There is no assembler or linker on the
  Atari.
- The cross compiler's MC path is:
  parser -> bytecode IR -> peephole/whole-program passes -> MC templates ->
  assembly -> `ca65`/`ld65` -> XEX.
- The peephole currently has about 156 rules: 95 common, 34 MC-specific, plus
  expansion/shortening/fold/state phases.  Roughly 93 rules have custom
  action lambdas and 48 have explicit guards; 4 patterns use `%e` spans.
- `mc-for.cc` is 615 lines: constant propagation, FOR rewrite (constant and
  variable limit/step) and RETURN cleanup.
- `mcode.cc` has about 87 templates plus the `CSTRING`, `USR_ADDR`, `USR_CALL`,
  `FLOAT` and `EQ_BYTE` special cases.
- `mc-tokens.cc` has 92 operand-table entries with these layouts:
  `""`, `b`, `v`, `w`, `l`, `f`, `s`, `vv`, `vl`, `wl`.
- The parser token values are the byte offsets of the 2-byte `JUMPTAB`
  entries.  They are not dense: the current int build reaches `TOK_INT_STR`
  = 192 and `TOK_XIO` = 196.  The 128-token budget is a count, not a range.
- The peephole pattern table therefore uses a **dense pattern ID** (`pid`)
  space, independent of the IR token values.  `pid` stays below 192; matcher
  opcodes use 192..255.
- MC-only tokens get unused bytecode values for the IR and their own dense
  pattern IDs.  The dump assigns both.
- The cross compiler's runtime symbols (`EXE_*`, `stack_l`, `clear_data`, ...)
  are resolved by the linker.  On the Atari the full runtime is shipped at a
  fixed address, so those operands are already final numbers; there are no
  unresolved symbols in the IR.

### 1.1 Invariant: untyped bytecode is enough

A read-only audit of all 156 patterns shows:

- no `%l` capture and `%w`/`%W`/`%c` capture ever occur at the same
  token/operand position;
- the only shared operand positions are `NUM` (`%w`, `%W`, `%c`) and `BYTE`
  (`%b`, `%B`), which are numeric/constant/symbol cases, not labels;
- with no unresolved symbols on the Atari, `%W` is `%w` and `%B` is `%b`;
- a few patterns intentionally match only a token and leave its operand in
  place (fused-token expansion and state rules).  They do not create a
  label/number ambiguity.

Therefore the Atari IR does **not** need per-operand type bits.  The token ID
and its operand layout are the type information.  The peephole builder must
still know which operands are labels for relocation, but that comes from the
token layout / `%l` capture.

A build-time validator must enforce this invariant: every operand capture must
be compatible with the declared token layout (`%l` only for `l`, `%w`/`%W`/
`%c` only for `w`, `%b`/`%B` only for `b`, `%v` only for `v`, `%s` only for
`s`).  This prevents a future rule from forcing a typed IR.

## 2. Architecture

Use a **post-pass expander** (design A in `MC-CODEGEN-PLAN.md`) rather than
emit-time expansion:

```text
BASIC source
  -> existing on-Atari parser
  -> bytecode buffer (tokens + operands + label tables)
  -> MC optimizer:
       peephole phases
       constant propagation
       FOR rewrite
       label/relocation updates
  -> MC template expander
  -> label/variable/runtime relocation
  -> XEX writer (runtime blob + code + heap)
```

Reasons:

- the peephole needs to see and rewrite a whole token stream; an emit-time
  expander would have to duplicate that state;
- the existing compiler already produces a token stream, and the existing
  label tables (`label_buf`, `laddr_buf`) can be reused;
- no typed IR is needed: a token-layout table and side relocation tables are
  enough;
- the MC runtime can be a fixed pre-linked blob, so no on-Atari linker is
  required.

The optimizer runs before final label resolution, so label operands can stay
as label IDs rather than final addresses.  This avoids rewriting every
reference's target address when code moves.

## 3. IR and data formats

### 3.1 Token IDs

- 0..196 (even): parser token values, as byte offsets of the `JUMPTAB`
  entries.  They are not dense and can exceed 191.
- unused byte values (normally odd): MC-only/internal tokens (`FOR_VAR`,
  `CMP_GT_W`, `BRANCH_NV*`, `ADD_VAR_STORE`, `CMP_*_V`, etc.) in the IR.
- 0..191 (dense): peephole **pattern IDs**.  Parser tokens and MC-only
  tokens each get one; this is independent of the IR byte value.
- 192..255: matcher opcodes, not tokens.
- The generated token map must therefore carry `(pid, ir_value, name, layout,
  origin)`.

Generate a single mapping usable by both the host and the Atari:
`token_id -> {name, operand_layout}`.  The host side can use the existing
`mc-tokens.cc` names; the Atari side needs a compact generated include.

### 3.2 Token layout table

The layout table is generated from `mc-tokens.cc`; it is not maintained by
hand.  For each token:

```text
layout ""   -> 0 operand bytes
layout "b"  -> 1 byte
layout "v"  -> 1 byte
layout "w"  -> 2 bytes
layout "l"  -> 2 bytes
layout "f"  -> 6 bytes
layout "s"  -> 1 length byte + data
layout "vv" -> 2 bytes
layout "vl" -> 3 bytes
layout "wl" -> 4 bytes
```

The matcher uses this table to find token boundaries and to validate captures.
For a partial pattern that matches only a token, the operand bytes are left
outside the match; the rewriter must not erase them.

### 3.3 Peephole pattern bytecode

```text
0..191      literal token ID
192         MATCH_END
193         MATCH_W       + slot
194         MATCH_W_ANY   + slot   (same as W on Atari)
195         MATCH_C       + slot
196         MATCH_B       + slot
197         MATCH_B_ANY   + slot   (same as B on Atari)
198         MATCH_V       + slot
199         MATCH_L       + slot
200         MATCH_L_MARK  + slot
201         MATCH_S       + slot
202         MATCH_ANY     + slot
203         MATCH_SPAN    + terminator token + slot
204         GUARD         + guard id
205         ACTION        + action id
```

A rule-table entry stores:

- phase, rule ID, first token;
- pattern offset/length;
- replacement offset/length, or action ID;
- guard ID (0 = none);
- number of capture slots and their names/kinds.

Simple replacements are a byte stream of **dense pattern IDs** (`pid`) and
`$slot` references.  A
`$label slot` replacement creates a label reference at the new output position;
a `$var slot` replacement records a variable fixup.  Complex rules use an
action ID.

The host dump must include the pattern source text next to the binary bytes so
the port can be reviewed and audited.

### 3.4 Labels and relocation

Recommended model: keep label **IDs** until final emission.

```text
label_defs[id] = code_offset
label_refs[i] = { patch_offset, label_id }
```

On a code rewrite that replaces `[begin,end)` with `new_len` bytes:

- `delta = new_len - (end - begin)`;
- shift `patch_offset` and `code_offset` for entries at/after `end`;
- label operands captured and re-emitted move to their new output positions;
  the builder updates their refs;
- dropped label operands remove their refs;
- duplicated label operands add refs;
- retargeting changes only `label_id`;
- a moved label definition changes one `label_defs` entry.

Final emission writes `code_base + label_defs[label_id]` at each
`patch_offset`.

This is close to the existing `label_buf`/`laddr_buf` model and avoids the
per-reference target-address updates that a flat 4-byte table would need.
A flat `{patch_offset, target_address}` table is workable if rules never
duplicate/retarget labels, but the jump-threading and FOR passes do.

Rules that match a token without its operand (`TOK_CALL`, `TOK_CJUMP`,
fused-push expansions) leave the label operand outside the match; the global
shift handles it.

### 3.5 Variables

The heap base follows the generated code, so code-size changes move every
variable address.  Keep a variable fixup table:

```text
var_refs[i] = { patch_offset, var_id }
```

At final layout, `address = heap_base + var_offset[var_id]`.  The peephole only
shifts `patch_offset`; variables are never retargeted.

### 3.6 Lines and DATA

- A line-start bitmap (or a sorted line-start list) is needed for the
  `valid_span` checks used by four rules.
- DATA is not a token in the host IR.  On the Atari use either:
  - a compiler-only DATA marker carrying the target, or
  - a DATA range table.
  Label references inside DATA must use the same relocation table.
  Prefer a side range table for the first version; it does not change the
  bytecode stream and keeps the bytecode output byte-identical.

## 4. Build-time generators

### 4.1 Peephole dump/generator

Add a host-only option, e.g.:

```sh
build/bin/fastbasic -mc-dump-peephole FILE
```

or a separate `build/bin/mc-peepgen FILE`.

It should build the MC rule tables (`make_peephole_rules(true)`), walk the
rules and emit:

- token ID/layout map;
- per phase/rule: rule ID, source pattern text, compiled pattern bytes,
  replacement source/bytes, capture names/kinds/slots, guard/action IDs,
  first token;
- a manifest of custom guards/actions with their source rule text.

The dump is not just documentation: it is the **generator** for the Atari
rule table.  Generate it at build time; do not maintain a second hand-written
rule set.

The generator needs access to the private `peep_rules::rules`/`by_first`;
add a public dump/iteration method or a host-only tool in the same translation
unit.  It must not change normal compilation output.

Add the capture/layout validator from section 1.1 and a host round-trip test:
decode the dumped pattern bytes, match a synthetic IR, and compare with the
C++ engine.

### 4.2 MC template generator

Pre-assemble the `mcode.cc` templates and special cases into binary fragments:

```text
fragment:
  code bytes
  fixups:
    kind: word/byte/variable/label/line/local-label/runtime-symbol
    code offset
    operand index or symbol ID
```

Implementation options:

1. host tool generates temporary `ca65` assembly per template, assembles and
   parses the listing/object to extract bytes/fixups;
2. a small host-side assembler for the template subset (simpler to control,
   about the same work).

The expander concatenates fragments, patches operands, resolves local
branches, and emits variables/labels/runtime symbols.

### 4.3 Runtime blob and symbol table

Link the MC runtime at a fixed address on the host, emit:

- a binary blob to embed in `fbc`/`fbci`;
- a symbol table mapping `EXE_*`, `stack_l`, `sptr`, etc. to final addresses.

Start with a full runtime blob (simpler); measure size in Phase 0.  If it is
too large, add a selective runtime table later.

## 5. Optimizer port

### 5.1 Matcher VM

Port the linear `peep_pattern` matcher to 6502:

- pattern byte interpreter;
- capture array (word/byte/var/label/string/span), fixed slots;
- token-layout-driven operand traversal;
- `%e` span scan and `valid_span` check;
- rule `by_first` index for speed;
- phase tables, applied in the same order as the host.

No backtracking is required beyond the host's linear match.

### 5.2 Rules, guards and actions

Port in this order:

1. data-only rules (simple replacement, no guard);
2. simple guards (constant comparisons, capture equality, range checks,
   label/any checks);
3. actions needed by the MC corpus (arithmetic folds, token emission,
   string/color/state);
4. the rest.

Use the host's `FASTBASIC_PEEPHOLE_DEBUG=1` output or `peephole-coverage` to
record which rules actually match in MC mode; port that set first.  Defer
`print-char` and `iochn` if they do not affect MC output meaningfully.

The replacement stream must distinguish literal operands, captured
words/bytes, captured labels and captured variables, so the relocation tables
are updated correctly.

### 5.3 Whole-program passes

In order:

1. `remove_unused_labels` (label definitions/references).
2. constant propagation (single-assignment constants).
3. FOR rewrite, staged: constant limit, variable limit, variable step,
   RETURN cleanup.
4. `remove_proc_call_args`.
5. `remove_saddr_saves`.

The FOR rewrite is the main performance optimization; without it the MC
output loses most of the 4x gain.  Port it with host/Atari IR conformance
tests.

## 6. MC code generation and output

- Expand tokens with the binary template table.
- Resolve local template labels/branches.
- Emit variable fixups; resolve after the final heap base is known.
- Resolve user labels; write the 2-byte targets.
- Append the MC runtime blob at its fixed address.
- Write the XEX header, runtime, generated code and heap.

Special cases:

- `CSTRING`: inline length/data and skip target;
- `USR_ADDR`/`USR_CALL`: keep the existing restrictions (no nested USR);
- `FLOAT`: 6-byte constant; FP support can be deferred;
- `EQ_BYTE`: inline compare/branch sequence;
- DATA blocks: copy as opaque bytes with relocation handling.

## 7. Memory model

The command-line compiler has roughly 40 KB available.  The MC compiler adds:

- peephole rule table and matcher;
- MC template table;
- MC runtime blob;
- label/variable tables;
- MC output buffer.

Phase 0 must measure each.  Design the expander to avoid a second full copy if
possible:

- the source is consumed during parsing; its buffer can be reused;
- expand bytecode to MC in place or in the free area after the bytecode;
- if a two-buffer design is too large, stream the output or expand from the
  end of the buffer backwards.

Document the minimum RAM and produce a clear "program too large for MC" error.

## 8. Verification

1. **Rule dump tests**: stable output; pattern bytes decode; capture/layout
   validator passes.
2. **Host/6502 matcher conformance**: run both engines on synthetic IR
   streams and on the MC corpus; compare matches and rewrites.
3. **IR conformance**: dump the optimized IR from the host and the Atari
   compiler for a corpus; compare token streams (allowing label addresses to
   differ if the test normalizes them).
4. **End-to-end**: compile tests with `fbc`/`fbci -mc` under mini65, run the
   generated XEX, compare output with the cross MC build.
5. **Bytecode baseline**: `make test`, the bytecode baseline and `fbi.xex`
   size must stay unchanged until the MC mode is explicitly enabled.
6. **Benchmarks**: `sieve`, `pi`, `mc-loops`, `mc-recursion` compile and run;
   record cycles/size.

## 9. Phases and acceptance

### Phase 0: design data and dump

- token `pid`/IR-value/layout generator;
- `-mc-dump-peephole` (or `mc-peepgen`);
- capture/layout validator;
- measure MC runtime blob, template table, rule table, compiler free memory;
- write this design record.

Acceptance: dump is stable; normal build/test unchanged; validator passes on
all generated rules; memory measurements recorded.

### Phase 1: 6502 matcher and simple rules

- matcher VM, capture slots, token layouts, `%e`/`valid_span`;
- simple replacement rules;
- host/6502 conformance test.

Acceptance: the matcher reproduces the host result on a synthetic corpus and
on the simple-rule subset of the test corpus.

### Phase 2: full rule subset, guards/actions

- MC corpus-relevant rules, guards and actions;
- label/variable relocation-aware replacer;
- phase ordering.

Acceptance: optimized IR from the Atari matches the host for the test corpus
(modulo label addresses); MC output unchanged in the host path.

### Phase 3: whole-program passes

- `remove_unused_labels`;
- constant propagation;
- FOR rewrite (staged);
- proc-argument and SADDR passes.

Acceptance: FOR and constant-propagation tests match host IR; the Atari
compiler handles variable limit/step/RETURN cases.

### Phase 4: templates, runtime, XEX

- template generator and expander;
- variable/label/runtime relocation;
- MC runtime blob;
- XEX writer.

Acceptance: Atari MC compiler produces a runnable XEX for a minimal program,
then for `mc-loops`, `sieve` and `pi`; outputs match the cross MC builds.

### Phase 5: integrate with `fbc`/`fbci`

- `-mc` option/mode in the command-line compiler;
- editor stays bytecode; bytecode baseline unchanged;
- native MC tests.

Acceptance: `Test: native` MC tests pass under mini65; bytecode paths
byte-identical; `fbi.xex` unchanged.

### Phase 6: later work

- FP MC;
- ROM/cart/5200;
- optional rules (`print-char`, `iochn`, label-target);
- selective runtime linking;
- performance tuning.

## 10. Immediate next step

Yes: start with the cross-compiler peephole dump, but include the token
layout map and the rule manifest in the same tool.  The first commit should:

1. add the token `pid`/IR-value/layout map (generated/shared);
2. add `-mc-dump-peephole` (or `mc-peepgen`) that serializes the MC rule
   tables: patterns, replacements, captures, guard/action IDs, first-token
   index, source text;
3. add the capture/layout validator and a stable-output test;
4. keep normal compilation, tests and the bytecode baseline unchanged.

This is low risk, establishes the binary format and the shared token map, and
gives the Atari matcher a generated table instead of a hand-maintained one.

## 11. Risks and open decisions

| Risk | Mitigation |
|:--|:--|
| 93 actions / 48 guards are the real port size | port only MC-corpus rules first; data-driven simple rules |
| `mc-for.cc` is as large as the peephole | stage it; host/Atari IR conformance tests |
| Label relocation across rewrites | label IDs + definitions; explicit move/drop/duplicate/retarget in the builder |
| Memory | measure in Phase 0; in-place/streaming expander; minimum-RAM error |
| Template/linker complexity | pre-assembled fragments + fixup descriptors; full runtime blob first |
| Rule divergence between host and Atari | dump/generate from one source; conformance tests |
| FP and custom ASM | defer; define unsupported-feature errors |

Open decisions:

- integer-only first (recommended) vs FP in v1;
- full runtime blob vs selective linker;
- data range table vs compiler-only DATA marker;
- label IDs (recommended) vs flat `{patch,target}` table;
- whether the IDE ever gets MC (currently no).
