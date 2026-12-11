;
; FastBasic - Fast basic interpreter for the Atari 8-bit computers
; Copyright (C) 2017-2026 Daniel Serpell
;
; This program is free software; you can redistribute it and/or modify
; it under the terms of the GNU General Public License as published by
; the Free Software Foundation, either version 2 of the License, or
; (at your option) any later version.
;
; This program is distributed in the hope that it will be useful,
; but WITHOUT ANY WARRANTY; without even the implied warranty of
; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
; GNU General Public License for more details.
;
; You should have received a copy of the GNU General Public License along
; with this program; if not, write to the Free Software Foundation, Inc.,
; 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
;
; MC walker item values.

.ifndef MC_WALKER_INC

; Exported from mc-walker.asm.  .global/.globalzp act as imports in the
; modules that include this file, and as exports in mc-walker.asm itself.
        .global         mc_walk_first, mc_walk_next, mc_walk_seek
        .global         mc_sort_label_order, mc_order_offset
        .globalzp       mc_w_off, mc_w_ptr, mc_w_tok, mc_w_have
        .globalzp       mc_w_next, mc_w_label, mc_w_ir_len, mc_sort_i, mc_sort_j

MC_WALKER_INC = 1

IR_TOKEN = 1
IR_LABEL = 128
IR_END = 0

.endif
