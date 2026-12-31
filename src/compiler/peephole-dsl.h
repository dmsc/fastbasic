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

// peephole-dsl.h: Load peephole rules from the compiler data files.
#pragma once

#include "peephole-patterns.h"
#include <string>
#include <vector>

namespace peephole_dsl
{
struct rule
{
    peep_rule value;
    std::string action_name;
    std::string guard_name;
    std::string replacement_text;
    std::string when_text;
    bool native_supported;
    int native_mode; // 0 = auto, 1 = yes, 2 = no
    std::string source;
    int line;

    rule(peep_rule &&v, std::string an, std::string gn, std::string rt,
         std::string wt, bool ns, int nm, std::string src, int ln)
        : value(std::move(v)), action_name(std::move(an)),
          guard_name(std::move(gn)), replacement_text(std::move(rt)),
          when_text(std::move(wt)), native_supported(ns), native_mode(nm),
          source(std::move(src)), line(ln)
    {
    }
};

struct phase
{
    std::string name;
    std::vector<rule> rules;
    explicit phase(std::string n) : name(std::move(n)) {}
};

struct program
{
    std::vector<phase> phases;
    bool loaded = false;
};

const std::vector<std::string> &phase_names();
const phase *find_phase(const program &p, const std::string &name);

// Load all files in order.  `mc` selects the MC preprocessing define.
bool load(const std::vector<std::string> &files,
          const std::vector<std::string> &search_path, bool mc, program &out,
          std::string &error);
} // namespace peephole_dsl
