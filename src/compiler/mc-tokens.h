/*
 * FastBasic - Fast basic interpreter for the Atari 8-bit computers
 * Copyright (C) 2017-2026 Daniel Serpell
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
 */

// mc-tokens.h: MC operand patterns per token
#pragma once
#include "codew.h"
#include <string>
#include <vector>

class parse;

// Returns the operand pattern for a token, or nullptr when the token is not
// present in the MC operand table.
//
// Operand kinds:
//   w  word value or word symbol/label
//   b  byte value or byte symbol
//   v  variable number
//   s  constant string
//   f  floating point constant (6 bytes)
//   l  control-flow label (word symbol)
//
// An empty pattern means "no operands".
const char *mc_operand_pattern(const std::string &tok);

// Returns every token name in the MC operand table, prefixed with "TOK_".
std::vector<std::string> mc_token_names();

// Checks that every token in the IR is followed by exactly the operands
// declared in the MC operand table.  Data blocks (labels placed in the DATA
// segment) are skipped.  Returns an empty string on success, or a diagnostic
// with the source line, token name and expected/actual kinds.
std::string verify_mc_operands(std::vector<codew> &code, parse &s);
