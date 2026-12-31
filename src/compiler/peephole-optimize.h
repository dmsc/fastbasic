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

// peephole-optimize.h: Analyze and optimize the loaded peephole rules.
#pragma once

#include <string>
#include <vector>

namespace peephole_dsl
{
struct program;

struct optimize_options
{
    bool mc = false;
    bool report = false;
    // Rule files for the other compiler variant, used by the report.
    const std::vector<std::string> *other_files = nullptr;
    const std::vector<std::string> *search_path = nullptr;
};

struct optimize_result
{
    std::string report;
    unsigned rules = 0;
    unsigned exact_duplicates = 0;
    unsigned same_pattern_groups = 0;
    unsigned shadowed = 0;
    unsigned target_only = 0;
    unsigned native_unsupported = 0;
    unsigned duplicates_removed = 0;
    unsigned metadata_merged = 0;
    unsigned metadata_unmerged = 0;
    unsigned shadowed_removed = 0;
    unsigned native_no_inferred = 0;
};

// Analyze the loaded rule program and apply the safe rule-set transforms.
// With options.report set, also build a human-readable report.
optimize_result optimize(program &rules, const optimize_options &options);
} // namespace peephole_dsl
