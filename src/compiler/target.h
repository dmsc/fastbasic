/*
 * FastBasic - Fast basic interpreter for the Atari 8-bit computers
 * Copyright (C) 2017-2025 Daniel Serpell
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
 * with this program.  If not, see <http://www.gnu.org/licenses/>
 */

// target.h: read target definitions
#pragma once
#include "peephole-dsl.h"
#include "synt-sm-list.h"
#include <memory>
#include <string>
#include <vector>

namespace syntax
{
class sm_list;
}

class target
{
  private:
    syntax::sm_list s;
    peephole_dsl::program peeps;
    std::string lib_name;
    std::string cfg_name;
    std::string lib_name_mc;
    std::string cfg_name_mc;
    std::string bin_extension;
    std::vector<std::string> ca65_args_;
    std::string peep_report;

  public:
    target();
    void load(std::vector<std::string> target_folder,
              std::vector<std::string> syntax_folder,
              std::vector<std::string> peephole_folder, std::string fname,
              bool mc, bool report_peephole = false);
    const syntax::sm_list &sl() const { return s; }
    const peephole_dsl::program &peepholes() const { return peeps; }
    const std::string &peephole_report() const { return peep_report; }
    std::string lib() const { return lib_name; }
    std::string cfg() const { return cfg_name; }
    std::string lib_mc() const { return lib_name_mc; }
    std::string cfg_mc() const { return cfg_name_mc; }
    std::string bin_ext() const { return bin_extension; }
    const std::vector<std::string> &ca65_args() const { return ca65_args_; }
};
