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

// for-desc.h: Compact FOR loop descriptor (portable C++/6502 contract)
#pragma once
#include <cstdint>

// Maximum number of simultaneously active (nested) FOR loops.  The 6502
// stores the table as 16 page-aligned, column-major entries of 16 bytes
// each (256 bytes).  Loops nested deeper stay generic.
constexpr unsigned FOR_MAX_DEPTH = 16;

// Variables use 0xFF as "none" (see MC-ATARI-PLAN.md).
enum : uint8_t
{
    FOR_NO_VAR = 0xFF
};

// for_desc::flags bits.
enum : uint8_t
{
    FOR_FLAG_OK = 0x01,
    FOR_FLAG_SIMPLE = 0x02,
    FOR_FLAG_LIMIT_VAR = 0x04,
    FOR_FLAG_STEP_VAR = 0x08,
    FOR_FLAG_RETURN_CLEANUP = 0x10,
    FOR_FLAG_HAS_BODY = 0x20,
    FOR_FLAG_HAS_EXIT = 0x40
};

// Structural description of one FOR loop, in the compact byte-offset form
// from MC-ATARI-PLAN.md §4.9.1:
//
//   body_idx = for_idx + 4   (TOK_FOR + TOK_CNJUMP + word)
//   exit_idx = next_idx + 4  (TOK_FOR_NEXT + TOK_CJUMP + word)
//
// Labels occupy zero IR bytes, so the body/exit label offsets are exactly
// body_idx/exit_idx.  Depth is the active stack index during analysis.
struct for_desc
{
    uint16_t marker;        // TOK_FOR_VAR offset, or 0xFFFF
    uint16_t for_idx;       // TOK_FOR offset
    uint16_t next_idx;      // TOK_FOR_NEXT offset
    uint16_t init_end;      // first item after the init store, or 0xFFFF
    uint16_t limit;         // int16 constant, or variable ID in the low byte
    uint16_t step;          // int16 constant, or variable ID in the low byte
    uint8_t var;            // loop variable ID
    uint8_t flags;          // FOR_FLAG_*
    uint8_t cleanup_start;  // index into the cleanup list
    uint8_t cleanup_count;  // number of cleanup entries
};

static_assert(sizeof(for_desc) == 16, "for_desc must stay compact");
