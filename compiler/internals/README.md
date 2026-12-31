# MC compiler internals

These notes describe the current machine-code compiler design:

- [Compiler passes](passes.md)
- [Native compiler state map](state.md)
- [Parser rules and parser bytecode](parser.md)
- [Peephole rules and encoding](peephole.md)
- [Machine-code generator](codegen.md)

They describe the shared host/native MC compiler.  The IDE compiler remains a
bytecode compiler; see `compiler/USAGE.md` for the user-facing cross-compiler
guide.
