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

; mc-common.inc: shared MC compiler state
; -----------------------------------------
;
; Included by both the file front end and the streaming front end.

        .export         mc_next_line, mc_compiler_start

        .include        "atari.inc"

        .segment "BSS"
mc_len:         .res    2
mc_have_line:   .res    1
mc_eof:         .res    1
mc_io_error:    .res    1

        .segment "MCGEN"
