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

// mc-peephole.cc: peephole passes specific to the MC target
//
// The last argument of a PROC call is pushed by the caller and immediately
// popped by the callee.  In MC, CALL/JUMP are plain jsr/jmp: they do not
// touch A/X, so the value can stay in AX and be stored directly by the
// callee's first VAR_STORE.  This removes one PUSH in every caller and the
// first POP in the callee.
//
// The first POP after a PROC label is always the last parameter (the prologue
// is emitted in reverse order).  TOK_POP is emitted only by the PROC
// parameter rule, so a POP after a label is unambiguously that prologue.

#include "mc-peephole.h"
#include "parser.h"
#include <map>
#include <set>
#include <string>
#include <vector>

namespace
{
// Collects call/jump sites to PROCs with at least one parameter.
// A PROC with no parameters has no POP and must not be touched: a PUSH before
// a zero-argument call can belong to an enclosing expression.
std::map<std::string, std::vector<size_t>>
collect_call_sites(std::vector<codew> &code, parse &s)
{
    std::map<std::string, std::vector<size_t>> sites;
    const std::string prefix = parse::label_prefix;
    for(size_t i = 0; i + 1 < code.size(); i++)
    {
        if(!code[i].is_tok("TOK_CALL") && !code[i].is_tok("TOK_JUMP"))
            continue;
        if(!code[i + 1].is_sword())
            continue;
        auto name = code[i + 1].get_str();
        if(name.compare(0, prefix.size(), prefix) != 0)
            continue;
        auto it = s.labels.find(name.substr(prefix.size()));
        if(it == s.labels.end() || !it->second.is_proc() ||
           it->second.num_params() <= 0)
            continue;
        sites[name].push_back(i);
    }
    return sites;
}

bool is_proc_label(codew &c, const std::string &name)
{
    return c.is_label() && c.get_str() == name;
}
} // namespace

void do_peephole_mc(parse &s)
{
    auto &code = s.full_code();
    auto sites = collect_call_sites(code, s);

    std::set<size_t> remove;
    for(auto &entry : sites)
    {
        auto &indices = entry.second;
        bool ok = !indices.empty();
        for(auto i : indices)
        {
            // The final argument push is immediately before the call/jump.
            if(i == 0 || !code[i - 1].is_tok("TOK_PUSH"))
            {
                ok = false;
                break;
            }
        }
        if(!ok)
            continue;

        // Find the PROC label and its first POP (the last parameter).
        size_t label = code.size();
        for(size_t j = 0; j < code.size(); j++)
            if(is_proc_label(code[j], entry.first))
            {
                label = j;
                break;
            }
        if(label == code.size() || label + 1 >= code.size() ||
           !code[label + 1].is_tok("TOK_POP"))
            continue;

        for(auto i : indices)
            remove.insert(i - 1);
        remove.insert(label + 1);
    }

    // Erase from the end so indices stay valid.
    for(auto it = remove.rbegin(); it != remove.rend(); ++it)
        code.erase(code.begin() + *it);
}
