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

// target.cc: read target definitions
#include "target.h"
#include "os.h"
#include "peephole-optimize.h"
#include "synt-optimize.h"
#include "synt-parser.h"
#include "synt-preproc.h"
#include "synt-pstate.h"
#include "synt-sm-list.h"
#include <fstream>
#include <iostream>
#include <utility>
#include <vector>

class target_file
{
  public:
    std::vector<std::string> target_path;
    std::vector<std::string> slist;
    std::vector<std::string> plist;
    std::vector<std::string> plist_mc;
    std::vector<std::string> ca65_args;
    std::string lib_name;
    std::string cfg_name;
    std::string lib_name_mc;
    std::string cfg_name_mc;
    std::string bin_ext;
    target_file(std::vector<std::string> target_path) : target_path(target_path) {}
    void read_file(std::string fname);
};

static std::string sub(std::string inp, size_t s, size_t e)
{
    if(s >= inp.size() || s >= e)
        return std::string();
    else if(e >= inp.size())
        return inp.substr(s);
    else
        return inp.substr(s, e - s);
}

void target_file::read_file(std::string fname)
{
    if(!fname.size())
        fname = "default";

    // Add extension if missing
    if(fname.find('.') == fname.npos)
        fname = os::add_extension(fname, ".tgt");

    if(!os::path_absolute(fname))
        fname = os::search_path(target_path, fname);

    std::ifstream f;
    f.open(fname);
    if(!f.is_open())
        throw std::runtime_error("Can't open target definition file '" + fname + "'");

    // Read:
    std::string line;
    while(std::getline(f, line).good())
    {
        // Parse line:
        auto s = line.find_first_not_of(" \t\r\n");
        // Skip blank lines and comments
        if(s != line.npos && line[s] != '#')
        {
            // split line into "key" and "args":
            auto e = line.find_first_of(" \t\r\n", s);
            auto a = line.find_first_not_of(" \t\r\n", e);
            auto key = sub(line, s, e);
            auto args = sub(line, a, line.npos);
            if(key == "include")
            {
                read_file(args);
            }
            else if(key == "library")
            {
                lib_name = args;
            }
            else if(key == "library-mc")
            {
                lib_name_mc = args;
            }
            else if(key == "config")
            {
                cfg_name = args;
            }
            else if(key == "config-mc")
            {
                cfg_name_mc = args;
            }
            else if(key == "extension")
            {
                bin_ext = args;
            }
            else if(key == "ca65")
            {
                size_t i = 0;
                while(i < args.size())
                {
                    auto e = args.find_first_of(" \t\r\n", i);
                    ca65_args.push_back(sub(args, i, e));
                    i = args.find_first_not_of(" \t\r\n", e);
                }
            }
            else if(key == "syntax" || key == "peephole" ||
                    key == "peephole-mc")
            {
                auto &list = key == "syntax"     ? slist
                             : key == "peephole" ? plist
                                                 : plist_mc;
                size_t i = 0;
                while(i < args.size())
                {
                    auto e = args.find_first_of(" \t\r\n", i);
                    list.push_back(sub(args, i, e));
                    i = args.find_first_not_of(" \t\r\n", e);
                }
            }
            else
                throw std::runtime_error("Bad key '" + key + "' in target file '" +
                                         fname + "'");
        }
    }
}

target::target() {}

void target::load(std::vector<std::string> target_path,
                  std::vector<std::string> syntax_path,
                  std::vector<std::string> peephole_path, std::string fname,
                  bool mc, bool report_peephole)
{
    // Read target file
    target_file f(target_path);
    f.read_file(fname);
    lib_name = f.lib_name;
    cfg_name = f.cfg_name;
    lib_name_mc = f.lib_name_mc;
    cfg_name_mc = f.cfg_name_mc;
    bin_extension = f.bin_ext;
    ca65_args_ = f.ca65_args;
    // Process all syntax files:
    syntax::preproc pre;
    syntax::parse_state p;
    syntax::syntax_parser pf(p, s);
    for(auto &name : f.slist)
    {
        std::ifstream ifile;
        ifile.open(os::search_path(syntax_path, name));
        if(!ifile.is_open())
            throw std::runtime_error("can't open syntax file: '" + name + "'");
        auto data = pre.read_input(ifile);
        p.reset(data.c_str(), name);
        if(!pf.parse_file())
            throw std::runtime_error("error parsing syntax file: '" + name + "'");
    }
    // Optimize
    syntax_optimize(s, false, false);

    // Load the peephole rules for the selected compiler mode.
    const auto &plist = mc && !f.plist_mc.empty() ? f.plist_mc : f.plist;
    std::string peep_error;
    if(!peephole_dsl::load(plist, peephole_path, mc, peeps, peep_error))
        throw std::runtime_error(peep_error);

    // Analyze the loaded rules.  The report compares against the other
    // compiler variant, so use that variant's rule list when available.
    const auto &other_plist =
        mc ? f.plist : (f.plist_mc.empty() ? f.plist : f.plist_mc);
    peephole_dsl::optimize_options peep_options;
    peep_options.mc = mc;
    peep_options.report = report_peephole;
    peep_options.other_files = &other_plist;
    peep_options.search_path = &peephole_path;
    auto peep_result = peephole_dsl::optimize(peeps, peep_options);
    peep_report = std::move(peep_result.report);
}
