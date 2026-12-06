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
var1:lo_p1      variable low byte + 1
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
length, literal bytes...        length is 1..127
$80|replacement, operand        replacement callback
$80                             end
```

The replacement callback receives an operand offset relative to the token
byte.  The callback IDs are:

```text
1  byte
2  lo
3  hi
4  word
5  lo_reloc
6  hi_reloc
7  word_reloc
8  label
9  var_lo
10 var_hi
11 var_lo_p1
12 var_addr
13 var_addr_p1
```

A `runtime` token gets a three-byte stub that calls the runtime symbol.  An
action token points directly at its handler.

## Native emitter

`src/mc-emit.asm` walks a template, copies literal runs to the output buffer,
and dispatches replacement callbacks through `mc_repl_tab_l/h`.  Replacement
callbacks read operands from the current walker item:

- byte/word/low/high replacements copy the operand;
- `_reloc` replacements adjust addresses that point into DATA;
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

The generated program does not contain the bytecode interpreter loop; the
small `$0080` chunk only holds the shared zero-page runtime support.

## Host output

The host path in `src/compiler/mcode.cc` emits CA65 assembly from the same DSL.
It uses the normal target `library-mc` and `config-mc` files, then CA65 and
LD65 produce the final XEX.  CSTRING, floating-point constants, and USR calls
are handled by host actions that mirror the native emitter.
