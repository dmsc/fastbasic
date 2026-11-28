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
; with this program.  If not, see <http://www.gnu.org/licenses/>.
;

; Pin the generated program's code address to the start of CODE and trampoline
; to the surviving MC compiler driver.  Code generation overwrites this stub.

        .import         mc_compiler_start
        .segment        "CODE"
        .export         bytecode_start
bytecode_start:
        jmp     mc_compiler_start

; vi:syntax=asm_ca65
