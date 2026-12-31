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

// ir-editor.h: IR adapter used by the FOR analysis/rewrite.
//
// The host implementation is over std::vector<codew>.  The 6502 version
// implements the same queries and replace operations over the raw IR byte
// stream, layout table and label/variable tables.
#pragma once
#include "codew.h"
#include "token-id.h"
#include <algorithm>
#include <cstddef>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

class ir_editor
{
  private:
    struct edit
    {
        size_t begin;
        size_t end;
        std::vector<codew> repl;
    };

    std::vector<codew> &code;
    std::vector<edit> edits;

  public:
    explicit ir_editor(std::vector<codew> &c) : code(c) {}

    size_t size() const { return code.size(); }
    bool empty() const { return code.empty(); }
    codew &item(size_t i) { return code[i]; }
    const codew &item(size_t i) const { return code[i]; }

    // Token queries.  The name<->ID conversion happens here, at the adapter
    // boundary, so the FOR core can compare TokenId values.
    bool is_token(size_t i, TokenId id) const
    {
        return i < code.size() && code[i].is_tok() &&
               code[i].get_tok() == token_name(id);
    }
    TokenId token(size_t i) const
    {
        if(i >= code.size() || !code[i].is_tok())
            return TokenId::Unknown;
        return token_id(code[i].get_tok());
    }
    bool is_tok(size_t i) const
    {
        return i < code.size() && code[i].is_tok();
    }
    bool is_varn(size_t i) const
    {
        return i < code.size() && code[i].is_varn();
    }
    bool is_byte(size_t i) const
    {
        return i < code.size() && code[i].is_byte();
    }
    bool is_word(size_t i) const
    {
        return i < code.size() && code[i].is_word();
    }
    bool is_label(size_t i) const
    {
        return i < code.size() && code[i].is_label();
    }
    bool is_sword(size_t i) const
    {
        return i < code.size() && code[i].is_sword();
    }
    int get_varn(size_t i) const { return code[i].get_varn(); }
    int get_val(size_t i) const { return code[i].get_val(); }
    std::string get_str(size_t i) const { return code[i].get_str(); }
    int linenum(size_t i) const { return code[i].linenum(); }

    // Next IR item.  The host vector already stores operands as items; the
    // 6502 adapter uses this to advance over a token and its operands.
    size_t next_item(size_t i) const { return i + 1; }

    // Queue a replacement of [begin,end) with repl.  The host applies all
    // edits in descending order, so the indices remain valid.  The 6502
    // implementation performs the equivalent in-place/gap move.
    void replace(size_t begin, size_t end, std::vector<codew> repl = {})
    {
        edits.push_back({begin, end, std::move(repl)});
    }
    void apply()
    {
        std::stable_sort(edits.begin(), edits.end(),
                         [](const edit &a, const edit &b) {
                             if(a.begin != b.begin)
                                 return a.begin > b.begin;
                             return a.end > b.end;
                         });
        for(auto &e : edits)
        {
            if(e.begin > e.end || e.end > code.size())
                throw std::runtime_error("ir_editor: invalid replace range");
            code.erase(code.begin() + e.begin, code.begin() + e.end);
            code.insert(code.begin() + e.begin, e.repl.begin(), e.repl.end());
        }
        edits.clear();
    }
};
