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

// peephole-handlers.h: Named host handlers for the peephole rule DSL.
#pragma once

#include "peephole-patterns.h"
#include <functional>
#include <map>
#include <string>

using peephole_action_fn =
    std::function<void(const peep_match &, peep_builder &)>;
using peephole_guard_fn = std::function<bool(const peep_match &)>;

const std::map<std::string, peephole_action_fn> &peephole_actions();
const std::map<std::string, peephole_guard_fn> &peephole_guards();
