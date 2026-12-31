# Machine-code generator

The MC code generator turns the optimized token stream into 6502 code.  The
host compiler emits CA65 assembly; the Atari-hosted compiler uses the same
definitions to generate template tables and emits bytes directly.

## Token layout

The token table in `src/compiler/mc-tokens.cc` is the single source of truth
for operand widths:

```text
b    byte
v    variable ID
w    word
l    label word
f    six-byte floating-point constant
s    length byte + data
vv   two variable IDs
vl   variable ID + word
wl   word + label word
vvvl three variable IDs + label word
vvwl two variable IDs + word + label word
```

`TOK_DATA` is special: its word operand is a length, and the following bytes
are opaque.  `TOK_CSTRING` uses the `s` layout.  The generated `mc-tok-class`
table groups tokens by layout so the native walker and emitter can fetch
operands without a full per-token table.

Token IDs are split into parser tokens (`0..127`), internal MC tokens
(`128..191`), and peephole opcodes (`192..255`).

## Code-generator definitions

`compiler/mc-codegen.def` is a small DSL:

```text
template NAME
    OPCODE operand
    ...
end

action NAME handler
runtime NAME SYMBOL
empty NAME
unused NAME
```

- `template` defines a fixed instruction sequence.
- `action` names a C++/6502 handler that builds code for a token.
- `runtime` emits a small `JSR` stub to an existing runtime symbol.
- `empty` defines a token that emits no code.
- `unused` documents a token that must not reach the generator.

Template operands use the token's operand positions:

```text
op1:byte        byte operand
op1:lo          low byte of a word operand
op1:hi          high byte
op1:word        both bytes
op1:lo_reloc    low byte, relocated for DATA
op1:hi_reloc    high byte, relocated for DATA
op1:word_reloc  both bytes, relocated for DATA
op1:label       label word
var1:lo         variable low byte
var1:hi         variable high byte
var1:addr       variable address
var1:addr_p1    variable address + 1
```

`lw:SYMBOL`, `lb:SYMBOL`, and `hb:SYMBOL` emit a word, low byte, or high
byte symbol.  Numeric literals and
expressions such as `$00` and `*+5` are also accepted.  Opcodes use the
standard 6502 mnemonics with suffixes `.I`, `.Z`, `.A`, `.ZX`, `.AX`, `.AY`,
`.IX`, and `.IY`.

## Generated tables

The host tool `-mc-codegen` reads the DSL and writes:

- `mc_tok_tab_l`/`mc_tok_tab_h`: one address per token, pointing at a
  template, an action handler, the empty template, or zero;
- `mc_tpl_*`: generated template byte streams;
- `mc_repl_tab_l`/`mc_repl_tab_h`: replacement callback addresses;
- a C++ header with the same token definitions for the host generator.

A template byte stream is:

```text
length|$40, literal bytes...    length is 1..63; bit 6 ends the stream
$80|(id-1)<<3|offset            replacement callback and operand offset
$40                             end with no literal bytes
```

A run without the end bit is followed by another literal run or a
replacement.  Zero-based replacement value 9 selects a byte from
`mc_tpl_lit_tab`; the three-bit operand offset is the table index.  Value 10
selects a two-byte entry from `mc_tpl_seq_tab`, with the offset equal to
the table index; the table stores the eight low bytes followed by the eight
high bytes.  The generator also splits longer runs that start with a table
pair.  Value 11 selects a shared
final literal run through `mc_tail_off`; the one-byte offset is added to
`mc_tail_0`, and the generator keeps all shared tails in one page.  It picks
up to eight common suffixes of final runs, stores each one once, and replaces
the suffix with the tail token after emitting any remaining prefix as a
non-final run.  A shared tail may itself end with another shared tail,
so common suffixes are not repeated in the table.  Values 0..8 are the
replacement callbacks below.  A
callback receives the operand offset relative to the token byte.  The
callback IDs are:

```text
1  byte
2  lo
3  hi
4  word
5  label
6  var_lo
7  var_hi
8  var_addr
9  var_addr_p1
```

The DSL spellings `lo_reloc`, `hi_reloc`, and `word_reloc` are accepted as
aliases for the plain low/high/word callbacks; DATA addresses are resolved by
label conversion.

A `runtime` token stores its runtime `EXE_*` target directly in the token
table; the high bit of the high-byte entry marks it as a direct JSR target.
An action token points directly at its handler.

## Native emitter

`src/mc-emit.asm` walks a template, copies literal runs to the output buffer,
and dispatches replacement callbacks through `mc_repl_tab_l/h`.  Replacement
callbacks read operands from the current walker item:

- byte/word/low/high replacements copy the operand;
- `label` adds a label fixup;
- variable replacements compute the final variable address from the variable
  ID and the output heap page.

The emitter checks the output buffer bound on every byte and sets
`MC_ERR_TOO_LARGE` on overflow.

## Two-pass native code generation

The native compiler emits code twice:

1. **Pass 1** starts with unknown label offsets, records the code offset of
   every label, and emits no final label values.
2. `mc_finish_layout` computes the page-aligned variable heap after the
   generated code.
3. **Pass 2** emits the same instruction sequence with final label addresses
   and the final variable page.

Both passes emit the same number of bytes for every item; only operand values
differ.  Forward references therefore need no separate branch fixup list.

## DATA, CSTRING, and output layout

Before code generation, `mc_extract_data` copies DATA blocks out of the IR and
records source/destination offsets.  `mc_patch_data` resolves the DATA address
list.  CSTRINGs are extracted after the peephole, before code generation, so
`mc_data_len` is final when code generation starts.

The native output is laid out as:

```text
runtime image
DATA / CSTRING blocks
generated code
variable heap (page aligned)
```

The runtime image starts at `$2000`.  DATA and code are staged in `CODE` but
load directly after the runtime.  Variables start on the page after the code.
The compiler patches the final variable page, variable count, and entry point
into the runtime image before writing the file.

## XEX output

`src/mc-xex.asm` writes:

1. a main chunk containing the runtime image followed by DATA/CSTRING/code;
2. a small interpreter chunk at `$0080`;
3. the normal XEX chunk headers and end marker.

Each chunk is submitted in one `PUTCHR` CIOV call.  A small descriptor table
holds each chunk's start address and length; the generated code length is
patched before writing, and the last write status is stored in `IOERROR` so
`mc_close_output` can still report write errors.

The generated program does not contain the bytecode interpreter loop; the
small `$0080` chunk only holds the shared zero-page runtime support.

## Host output

The host path in `src/compiler/mcode.cc` emits CA65 assembly from the same DSL.
It uses the normal target `library-mc` and `config-mc` files, then CA65 and
LD65 produce the final XEX.  CSTRING, floating-point constants, and USR calls
are handled by host actions that mirror the native emitter.
