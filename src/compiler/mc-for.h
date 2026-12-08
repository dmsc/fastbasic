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
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
 */

// mc-for.h: MC constant-limit FOR optimization
#pragma once
#include "codew.h"
#include "for-desc.h"
#include <cstddef>
#include <string>
#include <vector>

// Host-only adapter data for one loop.  The portable for_desc deliberately
// stores byte offsets and limit/step payloads but no codew indices, label
// names or depth; this table keeps the data needed to reproduce the host
// assembly output byte-for-byte.
struct for_host
{
    size_t marker = size_t(-1);
    size_t for_idx = 0;
    size_t body_idx = size_t(-1);
    size_t next_idx = 0;
    size_t exit_idx = size_t(-1);
    size_t init_end = size_t(-1);
    size_t limit_op = size_t(-1); // original variable-limit varn
    size_t step_op = size_t(-1);  // original variable-step varn
    unsigned depth = 0;
};

struct for_analysis
{
    std::vector<for_desc> loops;   // portable descriptors, closure order
    std::vector<for_host> host;    // parallel host adapter data
    std::vector<size_t> cleanup;   // host indices of FOR_EXIT tokens
};

// Structural analysis without rewriting.  Only loops at depth <
// FOR_MAX_DEPTH produce descriptors; deeper loops stay generic.
class ir_editor;
for_analysis analyze_for_loops(ir_editor &ed);

// Propagates conservative single-assignment constants.  Runs before the
// peephole so that expressions such as `Q-1` fold into literals.  The native
// compiler has 250 CP slots; larger variable maps skip the pass on both sides.
constexpr size_t MC_CP_MAX_VARS = 250;
void mc_propagate_constants(std::vector<codew> &code, size_t var_count,
                            const std::vector<std::string> *var_names = nullptr);

// Rewrites FOR loops over a direct variable to a pre-tested direct loop when
// the limit and step are constants or plain variables that the loop body does
// not write.  Runs after the peephole.
void mc_rewrite_for_loops(std::vector<codew> &code);
