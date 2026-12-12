---
title: "FastBasic Cross Compiler - Fast BASIC interpreter for the Atari 8-bit computers"
---

FastBasic Cross Compiler
========================

This is the FastBasic cross compiler. It takes a BASIC source, compiling to
an assembly file, and then via the CA65 assembler and LD65 linker (from the
CC65 tools) builds an Atari executable.


Installation
------------

Extract the FastBasic compiler on any folder. The CC65 tools are already
included in the archive.


Basic Usage
===========

For simple compilation of BAS files to XEX (Atari DOS executable), call the
`fastbasic` program, passing the BASIC source file as the first parameter.

- On Linux:

      /path/to/fastbasic myprog.bas

- On Windows:

      C:\path\to\fastbasic myprog.bas

Compiler targets
----------------
The compiler supports multiple possible targets, with different capabilities.
You can select the target with the `-t:` compiler option, from the following
list:

- `atari-fp`: Compile to an Atari 8-bit executable (`.xex`) with floating-point
  support. This is the default if no other target is selected.

- `atari-int`: Compile to an Atari 8-bit executable with only integer support.
  The compiled program will be a little smaller using this target, as no
  floating-point initialization is done.

- `atari-cart-fp`: Compile to an Atari 8-bit cartridge image (`.rom`), with
  floating point support. Currently, the cartridge support is limited to 8kB.

- `atari-cart-int`: Compile to an Atari 8-bit cartridge image (`.rom`), with
  only integer support.

- `atari-5200`: Compile to an Atari 5200 cartridge image (`.bin`), with only
  integer support. Note that not all statements are supported in the Atari
  5200, as the console lacks any file I/O.

This example produces a cartridge image for the Atari 8-bit computers:

     fastbasic -t:atari-cart-fp myprog.bas

Output files
------------

The compiler generates various files from the basic source:

- `XEX` file, standard Atari 8-bit executable. By default, the name of this
  file is taken from the name of the first source passed to the compiler,
  removing the original extension.

- `ROM` file, standard Atari 8-bit cartridge image.

- `BIN` file, standard Atari 5200 cartridge image.

- `LBL` file (only if the `-g` option is enabled), a list of labels, useful for
  debugging. This file includes a label for each line number in the basic
  source, and the name is the same as the `XEX` / `ROM` file but with the `lbl`
  extension.

Also, the following files are generated but removed at the end of the
compilation, except on errors or when the `-keep` options is enabled:

- `O` file, the assembled "object" files. Each source file is
  assembled/compiled to one object file, with the same name and the `o`
  extension. The object files are passed to the linker.

- `ASM` file, the assembly source. Each FastBasic source file produces one
  assembly file with the compiled program.

Machine-code output
-------------------

Machine-code output is the default. `-mc` selects it explicitly and `-bc`
switches back to bytecode generation. The generated program links against the
target's `library-mc` runtime and uses the `config-mc` linker configuration,
so it does not include the bytecode interpreter. The standard XEX, Atari 8-bit
cartridge, and Atari 5200 targets define both; a custom target that does not
(see "Syntax of the Target files") must be compiled with `-bc`, otherwise the
compiler stops with the error "target has no MC runtime". The `-n` option
(no optimizations) only exists for bytecode output: it implies `-bc`, and
combining it with `-mc` is an error. The Atari-hosted `FBC.COM` and `FBCI.COM`
compilers use the same IR, peephole rules, and code generator.

Advanced Usage
==============

The compilation is a three-step process:

- The compiler reads the basic source and produces an assembly file.

- The compiler calls the `CA65` assembler to produce an object file.

- The compiler calls the `LD65` linker to join the object file with the runtime
  library, generating the `XEX`, `ROM` or `BIN` depending on the target.

The compiler searches for the target, syntax, libraries and other tools in
the installation path and in the path in the `FASTBASIC_HOME` environment
variable.

Passing options to the compiler
-------------------------------

The compiler accepts the following options. Options taking an argument
normally use an `:` or an `=` to separate the option from the argument; `-o`
takes the next argument.

- **-t**:*target*  
  Selects the compilation target. The target definitions are searched in the
  compiler installation folder, with an `.tgt` extension.

  If this option is not given, the `default.tgt` file is loaded, currently this
  file simply includes the `atari-fp.tgt` file.

- **-v**  
  Shows the compiler version.

- **-n**  
  Disable all optimizations. The produced code is the same as that produced
  by the native IDE. This option implies `-bc`, as the machine-code generator
  needs the optimization passes to translate some tokens; using it together
  with `-mc` is an error. This is useful to debug problems with the
  optimization passes. This option should not be used normally.

- **-prof**  
  Helps in profiling the compiler generated code. Outputs statistics of
  the most used tokens and token pairs.

- **-g**  
  Generates a label file (`.lbl`) and an assembly listing for each source
  (`BAS` or `ASM`).

- **-d**  
  Enable parser debug options. This is only useful to debug the parser, as it
  writes the full parsing tree with all the tried constructs.

- **-l**  / **-l**:*extension*
  In addition to compiling the file, also write a prettified version of the
  input program, with all abbreviations expanded, one statement per line and
  indented code. This listing will be saved to a file with the same name as the
  input and given extension, or `.list` if no extension is supplied.
  This is useful to examine compiler errors in heavily abbreviated code

- **-ls**:*num*
  Instead of writing an expanded version of the program to the listing file,
  writes a short, minimized and abbreviated version, joining all statements in
  one big line so that each line is of *num* characters or less. This is useful
  to write short BASIC programs for size coding.
  **WARNING**: You should always verify that the minimized version compiles to
  the same as the original version, as the parser does not examine the full
  code when minimizing and it could write invalid code. Also, the minimizer
  does not remove extra parenthesis or join data statements. You should
  manually do those transformations beforehand.

- **-h**  
  Shows available compiler options.

- **-C**:*linker-file.cfg*  
  Use a different linker configuration file. For bytecode output the default is
  the target's `config` file, normally `fastbasic.cfg`; for MC output it is the
  target's `config-mc` file, normally `fastbasic-mc.cfg`.

- **-S**:*address*  
  Sets the start address of the compiled binary. The default value is `$2000`,
  set in the configuration file `fastbasic.cfg`. You can specify a different
  address to allow for a bigger DOS, or to have more memory available if you
  don't use a DOS. The address can be specified as decimal or hexadecimal with
  `0x` at front. This option is ignored when producing cartridge images.

- **-c**  
  Only compile to assembler; do not run the assembler or linker.

- **-mc**  
  Emit native 6502 machine code. This is the default for all targets. The
  output links against the target's `library-mc` runtime and `config-mc`
  linker configuration, so the target must define both; the standard
  `atari-fp`, `atari-int`, `atari-cart-fp`, `atari-cart-int` and `atari-5200`
  targets do.

- **-bc**  
  Emit bytecode instead of machine code.

- **-X**:*ca65-option*  
  Passes the given option to the CA65 assembler. See the CA65 documentation for
  valid options, some useful options are listed bellow:

  - **-X:-I***path*  
    Adds a path to search for assembly included files, used in your custom ASM
    sources.

  - **-X:-D***symbol*  
    Define an assembly symbol, used in custom ASM sources.

  When using `-X:` you can't use spaces between assembler options. Use multiple
  `-X:` for each space separated argument. For example, you can use
  `-X:-I -X:path ` as two options or `-X:-Ipath`, as both will pass the same
  option and value.

- **-s**:*segment_name*  
  Sets the name of the "section" where the compiler will place the generated
  code. The default segment is `BYTECODE`. If you change the segment you must
  ensure that there is a segment with that name in the linker configuration.

- **-DL**:*symbol=value*  
  Defines the linker symbol with the given value. This is used to pass options
  to the linker that alter the configuration.

  For example, passing `-DL:__CARTSIZE__=0x4000` when using the Atari 5200
  target will produce a 16kB cartridge binary instead of the 32kB default.

- **-o** *file*
  Select the output file name. By default it is derived from the name of the
  first source file.

- **-target-path**:*path*  
  Sets the list of paths where the target definition files are searched, as a
  list of folder names separated by `:`.

  The default is to search in the same folder as the compiler executable, and
  in the path in the `FASTBASIC_HOME` environment variable.

- **-syntax-path**:*path*  
  Sets the list of paths where the syntax grammar files are searched, as a list
  of folder names separated by `:`.

  The default path is the same as the target path with `syntax` folder at the
  end.

- **-peephole-path**:*path*  
  Sets the list of paths where the peephole rule files are searched, as a list
  of folder names separated by `:`.  The selected target file names the rule
  files, normally `peephole.def`.

  The default path is the same as the target path with `peephole` folder at
  the end.

- **-keep**  
  Do not remove the intermediate files on compilation.

The following options are used to build and test the compiler itself, and are
not needed to compile programs. See the documents in `compiler/internals` for
the details of the data they produce:

- **-mc-check**  
  Only verify that the MC operand table matches the generated token stream; no
  code is generated.

- **-mc-dump-ir**:*file*, **-mc-dump-ir-ops**:*file*  
  Write the token stream after the peephole optimizer, without or with the
  operands of each token. These options imply `-mc`.

- **-mc-dump-tokens**:*file*, **-mc-token-def**:*file*  
  Write the MC token enumeration for the Atari-hosted compiler, or the token
  metadata used by the code generator, and exit.

- **-mc-dump-peephole**:*file*, **-mc-dump-rules**:*file*  
  Write the MC peephole tables, or the peephole rules as assembly tables for
  the Atari-hosted compiler, and exit.

- **-peephole-report**:*file*  
  Write an analysis of the loaded peephole rules. The report lists exact
  duplicates, same-pattern rules with different guards or actions, rules
  shadowed by an earlier unconditional rule, rules present only in the
  selected compiler variant, and native rules that cannot be encoded without
  an explicit `native no`.

- **-mc-codegen**:*file*, **-mc-codegen-asm**:*file*, **-mc-codegen-h**:*file*  
  Read the code generator definitions from *file* (by default,
  `mc-codegen.def` is searched in the target path) and write the generated
  assembly tables and the C++ header. Both output options are required.

Linking other assembly files
----------------------------

The compiler supports linking to external assembly modules. You can pass them
on the `fastbasic` command line:

    fastbasic myprog.bas myasm.asm

This will compile `myprog.bas` to `myprog.asm` and then assemble the two files
together using CA65 and LD65. You can pass multiple `.asm` (or `.o`) files on
the command line. All the files will be assembled and linked together.

From the FastBasic source, you can reference any symbol via `@name`, for example:

    ' FastBasic code
    '
    ? "External USR sample:"
    ? USR( @Add_10, 25 )

The ASM file must export the `ADD_10` (always uppercase) symbol, for example:

```Assembler
    ; Assembly module
      .export ADD_10

    .proc ADD_10
      pla   ; Parameters are passed in the stack, in reverse order
      tax
      pla
      clc
      adc #10
      bcc no
      inx
    no:
      ; Return value in A/X registers
      rts
    .endproc
```

You can also export ZP symbols, to import them use `@@name`.

### Free zero-page area

Compiled programs leave the ZP area after the runtime variables free for
assembly/USR code.  The linker exports `__RTZP_RUN__`/`__RTZP_SIZE__` and
`__ZP_START__`/`__ZP_SIZE__`, so the first free byte is
`__RTZP_RUN__ + __RTZP_SIZE__` and the last is
`__ZP_START__ + __ZP_SIZE__ - 1`.

For the Atari 8-bit targets, the runtime ZP is placed immediately after the
`INTERP` area.  MC-compiled programs currently leave about 52 bytes;
bytecode programs leave about 34 bytes, because the interpreter needs more
runtime ZP.  The exact bounds vary by target and variant; use the linker
symbols rather than fixed addresses.  Do not use this area in programs that
also link the IDE/parser.


Extending the language
----------------------

The FastBasic compiler is extensible. The syntax is read at compilation time
from various files with the grammar and compilation rules (the `.syn` files in
the `syntax` folder).

The following sections show how to add simple functions and statements to the
language. You can look at the existing syntax files for more advanced usage.

The MC compiler has a separate code-generator definition table in
`compiler/mc-codegen.def`. When adding new tokens, either add a matching MC
template/action or compile with `-bc` to use the bytecode backend.


### Adding new functions

Suppose you want to add new functions to the language, to check if a console
key is pressed:

- `CSTART()`  : Returns 1 if the *START* key is pressed,
- `CSELECT()` : Returns 1 if the *SELECT* key is pressed,
- `COPTION()` : Returns 1 if the *OPTION* key is pressed,

To implement the functions above, the following FastBasic code could be used:

|Function| Equivalent Code           |
| ------ | ------------------------- |
| CSTART | `NOT (PEEK(53279) & 1)` |
| CSELECT| `NOT (PEEK(53279) & 4)` |
| COPTION| `NOT (PEEK(53279) & 4)` |

#### 1. Create a new target

First, you need to create a new target, let's call it `atari-extra`. Create a
file in the FastBasic compiler folder named `atari-extra.tgt`, with the
following contents:

    include atari-fp
    syntax console.syn

The first line reads the `atari-fp` target, so the new target will have
all the definitions already in the standard target.

The second line adds a new syntax from the file `console.syn`. This will be
appended to the syntax in the standard `atari-fp` target.

#### 2. Create a new syntax file

Now, create a `console.syn` file inside the syntax folder, with the following
content inside:

    INT_FUNCTIONS:
         "CSTART()"
         "CSELECT()"
         "COPTION()"

This defines three new functions, without parameters, and without any code
generated. You could now compile a simple program, but the resulting executable
will not run because the code for the functions is missing.

To add the code, you need to inspect the code generated for our test examples
and then use the `emit` keyword in the `console.syn` file to generate bytecode
based on what you found.

#### 3. Adding code for the new functions

Compile to assembler a simple basic source:

    PRINT NOT (PEEK(53279) & 1)

Use `fastbasic -bc -c simple.bas` and examine the generated assembly file.
You will see the following bytecode at the end:

    TOK_NUM
    53279
    TOK_PEEK
    TOK_PUSH_1
    TOK_BIT_AND
    TOK_COMP_0
    TOK_L_NOT
    TOK_INT_STR
    TOK_PRINT_STR

You can see that the code is similar to the basic source:

- Load number `53279`
- `PEEK` into that location
- Load number `1`
- Perform the `&` operation
- Compare the result with `0`
- Negate the result.
- Convert to string and `PRINT`.

We need to generate similar code for the `CSTART()` function. To do that, edit
the `console.syn` file, and add the emitted code:

    INT_FUNCTIONS:
         "CSTART()"   emit { TOK_NUM, &53279, TOK_PEEK, TOK_PUSH_1, TOK_BIT_AND, TOK_COMP_0, TOK_L_NOT }
         "CSELECT()"  emit { TOK_NUM, &53279, TOK_PEEK, TOK_PUSH, TOK_BYTE, 2, TOK_BIT_AND, TOK_COMP_0, TOK_L_NOT }
         "COPTION()"  emit { TOK_NUM, &53279, TOK_PEEK, TOK_PUSH, TOK_BYTE, 4, TOK_BIT_AND, TOK_COMP_0, TOK_L_NOT }

Note that the `emit` code needs to be on one line. The `&` symbol before
the `53279` indicates a 16-bit word value (two bytes) instead of a single byte.

#### 4. Testing the new language extensions

Now, you can compile this simple test program:

    ? "Press console keys,"
    ? "or any other key to exit:"
    REPEAT
     MSG$=""
     IF CSTART()  THEN MSG$=+"START "
     IF CSELECT() THEN MSG$=+"SELECT "
     IF COPTION() THEN MSG$=+"OPTION"
     IF MSG$ <> "" THEN ? MSG$
    UNTIL KEY()

Compile with:

    fastbasic -t:atari-extra myprog.bas

#### 5. Refactoring the code

Instead of writing the full code for each function, you can rearrange the code
to make the syntax smaller, and use constants to make it more generic, by
defining a new syntax table:

    SYMBOLS {
        CONSOL = $D01F
    }

    READ_CONSOLE:
         "()" emit { TOK_PUSH, TOK_NUM, &CONSOL, TOK_PEEK, TOK_BIT_AND, TOK_COMP_0, TOK_L_NOT }

    INT_FUNCTIONS:
         "CSTART"   emit { TOK_1 }       READ_CONSOLE
         "CSELECT"  emit { TOK_BYTE, 2 } READ_CONSOLE
         "COPTION"  emit { TOK_BYTE, 4 } READ_CONSOLE

Note the use of the symbol `CONSOL` instead of the number, and the rearranging
of the code to be more concise. 

Read more about bytecode in "Understanding the syntax files".


### Adding new statements

To add new statements, instead of expanding the table `INT_FUNCTIONS`, you need
to expand the table `STATEMENT`, but the logic is the same.

Also, to interface the interpreter with new assembly functions, you can `emit`
code similar to an `USR()` call, and process the parameters in the assembly.

Let's implement a new statement, `WAIT` that can wait for a vertical line in
the screen.

The simple assembly version of this statement would be:

```Assembler
    .export DO_WAIT
    .include "atari.inc"

    DO_WAIT:
        ; Line number is in accumulator already
    loop:
        cmp VCOUNT
        bcc loop
        rts
```

Save this file as `wait.asm`.

Now, we can edit our `atari-extra.tgt` target file, and add a new syntax file
to it:

    include atari-fp
    syntax console.syn wait.syn

And same as the first example, add a new syntax file, `wait.syn`, with
this content:

    SYMBOLS {
        DO_WAIT = import
    }

    STATEMENT:
        "WAit" emit { TOK_NUM, &DO_WAIT, TOK_USR_ADDR} EXPR emit { TOK_USR_CALL }

Now, you can compile this simple example:

    DO
      WAIT 40
      POKE $D018, $36
      WAIT 80
      POKE $D018, $C8
    LOOP

The command line to compile should be:

    fastbasic -t:atari-extra testw.bas wait.asm

Testing the resulting file, you should see three color zones on the screen.

There some parts of the syntax file that needs explanation:

- The `"WAit"` string is specified with mixed case. The lower-case characters
  denote "optional" part of the name, so you can abbreviate this new statement
  as "WA." or "WAI.".

- We are loading the `DO_WAIT` address into the `USR` calling address as the
  first step in the generated code. This is needed to be able to call the
  assembly code without a parameter in the accumulator.

- To get the value of the symbol `DO_WAIT`, we need to specify `import` as the
  symbol value. This means the value will be filled by the linker.

- Then, we are expecting an `EXPR`. This syntax specifies an integer
  expression. The parser will parse any expression that gives am integer number
  here, and the result will be placed in the `A` and `X` registers.


### Syntax of the Target files

The target files (with `.tgt` extension) allow us to change many aspects of the
compilation process.

The syntax of the files is line oriented, with one command per line. The list
of commands is the following:

- `#`: A line that starts with a sharp symbol is a comment. The rest of the
       line is ignored.

- `include`: Includes all the target definitions for the named file. If the
             file name given does not have an extension, `.tgt` is added.

- `library`: Gives the name of the library to link with a compiled FastBasic
             program for this target. Only one library file is allowed. The
             last one read takes precedence.

- `config`: Gives the name of the linker configuration file used for this
            target.

- `library-mc`: Like `library`, but for the runtime linked with machine-code
                output (`-mc`, the default). A target without it can only be
                compiled with `-bc`.

- `config-mc`: Like `config`, but for machine-code output.

- `extension`: Gives the extension of the compiled file for this target.

- `ca65`: Gives a list of options to pass to the `CA65` assembler. Multiple
          options are appended after existing assembler options.

- `syntax`: Gives a list of syntax files to read, defining the syntax of all
            the language. Multiple files are read in the order given, and
            all definitions are merged together.


### Understanding the Syntax files

The syntax files (with `.syn` extension) define the full parsing rules of the
FastBasic language. There are no predefined rules in the parser. The whole
language is defined in the included `.syn` files.

In the top level, the syntax files are composed of *tokens*, *symbols*,
*external routines* and *rules*.

The *tokens* are a list of bytecode language instructions available to the
parser for the compiled code. The FastBasic interpreter supports up to 128
tokens. Most implement core functionality (like adding two numbers, or loading
the value of a variable, etc.). The tokens are listed in a special `TOKENS`
section:

    TOKENS {
       token-1, token-2
       token-3
       ...
    }

The *external routines* are routines that can be called from the parser to
parse special constructs, or modify compiler state outside the parser. Examples
are adding a variable to the list of variables, checking if a variable name is
already defined, parsing a number or string, etc. The external routines are
listed in a special `EXTERN` section:

    EXTERN {
       name_1, name_2
       name-4
       ...
    }

There is an important external rule `E_EOL` that matches at the end of the
input line.

All external routines used in the parser needs to be implemented in the
compiler in C++ *and* in the 6502 compiler in assembly, or the parser will fail.

The *symbols* are a list of symbols available to the parser to use for the
compiled code. This allows the parser to include names instead of numeric
constants for the compiled code, and allows using symbols from the library.

The named *rules* define a part of the syntax that the parser understands. They
are defined using a name followed by a colon:

    NAME: rule description
        pattern-1
        pattern-2
        ...

The *NAME* of the rule must start with a letter, and can contain any number of
letters, numbers or underscores. On the other hand the *rule description* is
one line of any text that is shown when the parser encounters a syntax error
when expecting this rule.

Each *pattern* defines a posible parsing for this rule. Each pattern is tried
from the first to the last, and the first pattern that matches allows the rule
to match. If after trying all the patterns, the last one does not match, the
rule fails to match.

The patterns must be in one line, and must begin with at least one space to
differentiate from a rule definition.

The patterns can contain the following:

- Text enclosed in double quotes (`"`). The rule matches if all the text in the
  quotes matches the input, ignoring case - the parser is case insensitive.

  The FastBasic parser also supports abbreviations: Any lower-case letter in the
  quoted text is optional, if in that place of the input is a dot, the rest of
  the quoted text is skipped.

  For example, the pattern `"HEllo!!"` matches the text `HELLO!!`, `HE.`,
  `HEL.` or `HELL.`.

- The name of a rule. This matches if the rule matches here.

- The name of an external rule. This matches if called code returns true.

- The word `emit` followed by a token, symbol or number. This instructs the
  parser to output the given token, symbol or number to the compiler. The
  symbols and numbers produces one byte in the output, except when the symbol
  is prepended with an ampersand (`&`) that produces two bytes (a `word`).

  You can also follow the `emit` with a list of symbols enclosed in curly
  braces ( `{` and `}` ).

The last pattern in a rule can also be the special word `pass`. This makes the
parser accept the rule even if no other pattern matched, effectively making
the rule optional.

Finally, there is a special rule named `PARSE_START` that the parser calls for
each line in the input.

The parsing rules are based in the PEG grammar syntax, but simplified to make
the 6502 parser simpler and faster. You can convert PEG rules to FastBasic
syntax rules by simple replacing:

- An optional rule `RULE ?`:

      RULE_OPT:
        RULE
        pass

- An optional and repeatable rule `RULE *`:

      RULE_OPT_REP:
        RULE RULE_OPT_REP
        pass

- A repeatable rule `RULE +`:

      RULE_REP:
        RULE RULE_MORE

      RULE_MORE:
        RULE RULE_MORE
        pass


