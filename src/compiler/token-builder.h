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

// token-builder.h: Shared IR emission for the peephole and FOR rewrite.
#pragma once
#include "codew.h"
#include "token-id.h"
#include <string>
#include <utility>
#include <vector>

class token_builder
{
  protected:
    int line;

  public:
    std::vector<codew> out;

    explicit token_builder(int l) : line(l) {}
    void set_line(int l) { line = l; }
    int get_line() const { return line; }

    void tok(std::string t) { out.push_back(codew::ctok(std::move(t), line)); }
    void tok(TokenId id) { tok(std::string(token_name(id))); }
    void word(int v) { out.push_back(codew::cword(v, line)); }
    void byte(int v) { out.push_back(codew::cbyte(v, line)); }
    void symbol(std::string s)
    {
        out.push_back(codew::cword(std::move(s), line));
    }
    // Label references are word symbols in the current IR.  Keep the
    // portable name used by the FOR rewrite/6502 model.
    void label(std::string s) { symbol(std::move(s)); }
    void varn(std::string name, int id)
    {
        out.push_back(codew::cvarn(std::move(name), id, line));
    }
    void string(std::string s)
    {
        out.push_back(codew::cstring(std::move(s), line));
    }
    // Copy an existing item or span unchanged, preserving its line number.
    void raw(const codew &c) { out.push_back(c); }
    void raw(const std::vector<codew> &v)
    {
        out.insert(out.end(), v.begin(), v.end());
    }
};
