; MC pass-private low-memory scratch
; ----------------------------------
;
; The parser has finished before any of these segments is used.  Each pass
; gets a separate linker memory area at the same address, so the layouts
; overlay instead of concatenating.  Scratch is dead before code generation
; and XEX writing begin.
;
; Do not call CIO, input, string-index, or FP math-pack helpers while a pass's
; scratch is live.  Shared matcher/walker/rewrite state stays in BSS.

MC_SCRATCH_BASE = $0400
MC_SCRATCH_SIZE = $0300

MC_CP_MAX_VARS = 96
MC_CP_SIZE = MC_CP_MAX_VARS * 8

MC_SADDR_LIVE_SIZE = 128
MC_SADDR_DEL_SIZE = 256
MC_SADDR_SIZE = MC_SADDR_LIVE_SIZE + MC_SADDR_DEL_SIZE + 5

MC_FOR_CLEANUP_SIZE = 64
MC_FOR_SIZE = 96

MC_PROC_FLAGS_SIZE = 256
MC_PROC_DEL_SIZE = 256
MC_PROC_SIZE = MC_PROC_FLAGS_SIZE + MC_PROC_DEL_SIZE + 9
