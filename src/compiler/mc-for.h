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
#include <vector>

// Propagates conservative single-assignment constants.  Runs before the
// peephole so that expressions such as `Q-1` fold into literals.
void mc_propagate_constants(std::vector<codew> &code);

// Rewrites FOR loops over a direct variable to a pre-tested direct loop when
// the limit and step are constants or plain variables that the loop body does
// not write.  Runs after the peephole.
void mc_rewrite_for_loops(std::vector<codew> &code);
