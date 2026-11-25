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

// for-rule.h: Local FOR rewrite rules (see MC-ATARI-PLAN.md §4.9.2).
//
// The host applies this table; the same records/action IDs are the 6502
// input.  The pattern/replacement fields are zero until the generated
// data-only pattern table lands; the actions build the fragments from
// for_state.
#pragma once
#include <cstdint>

enum : uint8_t
{
    FOR_KIND_INIT = 0,
    FOR_KIND_TEST,
    FOR_KIND_UPDATE,
    FOR_KIND_NEXT,
    FOR_KIND_CLEANUP,
    FOR_KIND_KEEP
};

enum : uint8_t
{
    FOR_GUARD_NONE = 0,
    FOR_GUARD_TEST_CONST,
    FOR_GUARD_TEST_VAR,
    FOR_GUARD_UPDATE_CONST,
    FOR_GUARD_UPDATE_VAR,
    FOR_GUARD_CLEANUP,
    FOR_GUARD_KEEP
};

enum : uint8_t
{
    FOR_ACT_INIT = 0,
    FOR_ACT_TEST_CONST,
    FOR_ACT_TEST_VAR,
    FOR_ACT_UPDATE_CONST,
    FOR_ACT_UPDATE_VAR,
    FOR_ACT_NEXT,
    FOR_ACT_CLEANUP,
    FOR_ACT_KEEP_GENERIC
};

enum : uint8_t
{
    FOR_RULE_USES_FOR_STATE = 0x01,
    FOR_RULE_CREATES_LABEL = 0x02
};

// Compact 10-byte record: two word offsets, then six bytes.  Keep this layout
// stable; the 6502 table uses the same field order.
struct for_rule
{
    uint16_t pattern_off;
    uint16_t repl_off;
    uint8_t kind;
    uint8_t pattern_len;
    uint8_t repl_len;
    uint8_t guard_id;
    uint8_t action_id;
    uint8_t flags;
};

static_assert(sizeof(for_rule) == 10, "for_rule must stay compact");

// Action-based rules.  Data-only pattern/replacement entries are added by the
// Phase 2/3 generator; the actions and guards are already the shared contract.
static const for_rule for_rules[] = {
    {0, 0, FOR_KIND_INIT, 0, 0, FOR_GUARD_NONE, FOR_ACT_INIT,
     FOR_RULE_USES_FOR_STATE},
    {0, 0, FOR_KIND_TEST, 0, 0, FOR_GUARD_TEST_CONST, FOR_ACT_TEST_CONST,
     FOR_RULE_USES_FOR_STATE},
    {0, 0, FOR_KIND_TEST, 0, 0, FOR_GUARD_TEST_VAR, FOR_ACT_TEST_VAR,
     FOR_RULE_USES_FOR_STATE},
    {0, 0, FOR_KIND_UPDATE, 0, 0, FOR_GUARD_UPDATE_CONST,
     FOR_ACT_UPDATE_CONST, FOR_RULE_USES_FOR_STATE},
    {0, 0, FOR_KIND_UPDATE, 0, 0, FOR_GUARD_UPDATE_VAR, FOR_ACT_UPDATE_VAR,
     FOR_RULE_USES_FOR_STATE},
    {0, 0, FOR_KIND_NEXT, 0, 0, FOR_GUARD_NONE, FOR_ACT_NEXT,
     FOR_RULE_USES_FOR_STATE},
    {0, 0, FOR_KIND_CLEANUP, 0, 0, FOR_GUARD_CLEANUP, FOR_ACT_CLEANUP,
     FOR_RULE_USES_FOR_STATE},
    {0, 0, FOR_KIND_KEEP, 0, 0, FOR_GUARD_KEEP, FOR_ACT_KEEP_GENERIC, 0},
};
