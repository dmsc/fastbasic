FastBasic - Fast BASIC interpreter for the Atari 8-bit computers
----------------------------------------------------------------

This is a fast interpreter for the BASIC language on the Atari 8-bit computers
and the Atari 5200 console.

The current features are:

- Support for Atari floating point and 16-bit integer variables;
- Support for string arrays, substrings and concatenation;
- Small size (the full floating-point IDE is about 9.4 KiB, the integer IDE
  about 7.9 KiB, the command-line FBC/FBCI compilers are about 15.7 KiB (FP) or
  14.2 KiB (INT), and compiled programs use about 3k of runtime);
- Two compilers: the full-screen IDE includes a fast built-in compiler, while
  the command-line `FBC`/`FBCI` compilers use machine-code optimization for
  maximum speed;
- Fast execution on the sieve benchmark (about 4x faster than compiled
  Turbo-BASIC XL with the IDE compiler, and about 20x faster with FBC/FBCI);
- Modern syntax (no line numbers, many control structures);
- Procedures and integer functions with parameters and short calling syntax;
- Feels "alike" TurboBASIC XL, with many of the extended statements;
- Integrated editor and compiler running in the Atari 8-bit;
- A cross-compiler is available that directly compiles sources to Atari
  executables on any modern PC;
- Statements for Player/Missile graphics and Display List Interrupts.

For support, use the GitHub bug-tracker or see the AtariAge thread at:
**https://forums.atariage.com/topic/395587-a-fasterbasic-fastbasic-50-beta/**


Downloading
-----------

Download the latest release from GitHub here:
**[/releases/latest](https://github.com/dmsc/fastbasic/releases/latest)**

There is an `ATR` disk image for the Atari 8-bit computers and binaries of the
cross-compiler for different platforms.


Manual
------

There is a full manual with all the supported syntax in the file **[manual.md](manual.md)**.

To use the cross-compiler, download from the releases and see **[compiler/USAGE.md](compiler/USAGE.md)** for instructions.

For the Atari 5200 support, read the **[Atari 5200 manual appendix](a5200.md)**.


Sample files
------------

There are samples for the **[integer only compiler](samples/int/)** and for the **[floating point compiler](samples/fp/)**, in addition to more test programs in the **[testsuite/tests/](testsuite/tests/)** folder. The disk image contains the BASIC sources; compile them with the IDE or with `FBC`/`FBCI` to create the executables.


License
-------

FastBasic is free software under the terms of the GNU General Public License,
either version 2 or later, see the file [LICENSE](LICENSE) for the full text.

The runtime is also under the following linking exception:

> In addition to the permissions in the GNU General Public License, the authors
> give you unlimited permission to link the compiled version of this file into
> combinations with other programs, and to distribute those combinations without
> any restriction coming from the use of this file. (The General Public License
> restrictions do apply in other respects; for example, they cover modification
> of the file, and distribution when not linked into a combine executable.)

This means that you can distribute the compiled result of any program written
by you under any license of your choosing, either proprietary or copyleft.


Compiling the sources
---------------------

To compile the sources, you only need a C++ compiler and the `make` tool.

Type `make` to build all sources to a "fastbasic.atr" disk image.

There is also a test-suite that tests various source files compiled with the
Atari compiler and the cross compilers, you can run the test-suite by typing
`make test`


Building the docs
-----------------

To build the documentation, you need:

- Pandoc (https://pandoc.org/)
- LaTeX (https://www.latex-project.org/)
- Source Sans Pro typeface (https://www.ctan.org/tex-archive/fonts/sourcesanspro/)
  (on Ubuntu, you can just install the package `texlive-fonts-extra`)

