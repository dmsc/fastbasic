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

// synt-emit-asm.cc: emit parser as an ASM file
#include "synt-emit-asm.h"

#include <algorithm>
#include <iostream>
#include <numeric>
#include <ostream>
#include <sstream>
#include <string>
#include <vector>

using namespace syntax;
using dcode = statemachine::dcode;

namespace
{
class asm_emit
{
  private:
    std::ostream &os;
    const statemachine &sm;
    size_t emitted_bytes = 0;

    std::vector<std::string> transform_bytes(const std::vector<dcode> &data)
    {
        // Transform word constants to low/high:
        std::vector<std::string> ret;
        for(auto &c : data)
        {
            switch(c.type)
            {
            case dcode::d_word_sym:
                ret.push_back('<' + c.str);
                ret.push_back('>' + c.str);
                break;
            case dcode::d_word_val:
                ret.push_back(std::to_string(c.num & 0xFF));
                ret.push_back(std::to_string(c.num >> 8));
                break;
            case dcode::d_byte_val:
                ret.push_back(std::to_string(c.num & 0xFF));
                break;
            case dcode::d_byte_sym:
            case dcode::d_token:
                ret.push_back(c.str);
                break;
            }
        }
        return ret;
    }
    void print_bytes_n(std::vector<std::string>::const_iterator data, size_t n)
    {
        if(!n)
            return;
        if(n > max_emit_bytes)
        {
            // Can't emit more than max bytes, split
            print_bytes_n(data, max_emit_bytes);
            print_bytes_n(data + max_emit_bytes, n - max_emit_bytes);
        }
        else
        {
            os << "\t.byte SM_EMIT_" << n;
            for(size_t i = 0; i < n; i++, data++)
                os << ", " << *data;
            os << "\n";
            emitted_bytes += n + 1;
        }
    }
    void print_bytes_ret_n(std::vector<std::string>::const_iterator data, size_t n)
    {
        os << "\t.byte ";
        if(n == 1)
            os << "SM_ERET";
        else
            os << "SM_ERET_" << n;
        for(size_t i = 0; i < n; i++, data++)
            os << ", " << *data;
        os << "\n";
        emitted_bytes += n + 1;
    }
    void print_bytes_ret(const std::vector<dcode> &data)
    {
        auto x = transform_bytes(data);
        if(!x.size())
            print_return();
        else if(x.size() <= max_emit_bytes)
            print_bytes_ret_n(x.begin(), x.size());
        else
        {
            size_t last = x.size() % max_emit_bytes;
            if(!last)
                last = max_emit_bytes;
            print_bytes_n(x.begin(), x.size() - last);
            print_bytes_ret_n(x.begin() + (x.size() - last), last);
        }
    }
    void print_bytes(const std::vector<dcode> &data)
    {
        auto x = transform_bytes(data);
        print_bytes_n(x.begin(), x.size());
    }
    void print_literal(std::string str)
    {
        emitted_bytes += str.size();
        for(auto &ch : str)
        {
            if((unsigned char)ch >= 0x7A)
                os << "\t.error \"literal character in reserved parser opcode "
                      "range\"\n";
            if(ch >= ' ' && ch < 127 && ch != '\'')
                os << "\t.byte \'" << ch << "\'\n";
            else
                os << "\t.byte " << (ch & 0xFF) << "\n";
        }
    }
    void print_return()
    {
        os << "\t.byte SM_RET\n";
        emitted_bytes++;
    }
    void print_return_end()
    {
        os << "\t.byte SM_RET_END\n";
        emitted_bytes++;
    }
    void print_return_ret()
    {
        os << "\t.byte SM_RET_RET\n";
        emitted_bytes++;
    }
    void print_bytes_ret_end(const std::vector<dcode> &data)
    {
        auto x = transform_bytes(data);
        if(!x.size())
            print_return_end();
        else
        {
            print_bytes_n(x.begin(), x.size() - 1);
            os << "\t.byte SM_ERET_END, " << x.back() << "\n";
            emitted_bytes += 2;
        }
    }
    void print_call(std::string sub)
    {
        os << "\t.byte SMB_" << sub << "\n";
        emitted_bytes++;
    }
    void print_line(const std::vector<statemachine::pcode> &pc, int lnum,
                    bool fold_end = false, bool fold_ret_ret = false)
    {
        // os << "\t; " << lnum << "\n";
        for(size_t i = 0; i < pc.size(); i++)
        {
            const auto &c = pc[i];
            bool last = fold_end && i + 1 == pc.size();
            switch(c.type)
            {
            case statemachine::pcode::c_literal:
                print_literal(c.str);
                break;
            case statemachine::pcode::c_emit:
                print_bytes(c.data);
                break;
            case statemachine::pcode::c_emit_return:
                if(last)
                    print_bytes_ret_end(c.data);
                else
                    print_bytes_ret(c.data);
                break;
            case statemachine::pcode::c_call_ext:
            case statemachine::pcode::c_call_table:
                print_call(c.str);
                break;
            case statemachine::pcode::c_return:
                if(last)
                    print_return_end();
                else if(fold_ret_ret && i + 1 == pc.size())
                    print_return_ret();
                else
                    print_return();
                break;
            }
        }
    }

  public:
    asm_emit(std::ostream &os, const statemachine &sm) : os(os), sm(sm) {}
    size_t byte_size() const { return emitted_bytes; }
    void print()
    {
        os << sm.name() << ":\t; " << sm.line_num() << "\n";
        auto &code = sm.get_code();
        bool fold_end = false;
        if(!sm.is_complete() && !code.empty() && !code.back().pc.empty())
        {
            auto type = code.back().pc.back().type;
            fold_end = type == statemachine::pcode::c_return ||
                       type == statemachine::pcode::c_emit_return;
        }
        for(size_t i = 0; i < code.size(); i++)
        {
            bool ret_ret =
                i + 1 < code.size() && !code[i].pc.empty() &&
                code[i].pc.back().type == statemachine::pcode::c_return &&
                code[i + 1].pc.size() == 1 &&
                code[i + 1].pc[0].type == statemachine::pcode::c_return;
            print_line(code[i].pc, code[i].lnum,
                       fold_end && i + 1 == code.size(), ret_ret);
            if(ret_ret)
                i++;
        }
        if(!sm.is_complete() && !fold_end)
        {
            os << "\t.byte SM_EXIT\n";
            emitted_bytes++;
        }
        os << "\n";
    }
};
} // namespace

bool syntax::syntax_emit_asm(std::ostream &hdr, std::ostream &out, sm_list &sl)
{
    // Output header
    hdr << "; Syntax state machine - header\n"
           "; -----------------------------\n"
           "; This is a generated file - do not modify\n"
           "\n"
           "; Token Values\n";

    for(auto i : sl.tok.map())
        hdr << "\t.importzp " << i.first << "\n";
    hdr << "\n";
    hdr << "\t.assert\tTOK_END = 0, error, \"TOK_END must be 0\"";

    // Output parser state machine
    out << "; Syntax state machine\n"
           "; --------------------\n"
           "; This is a generated file - do not modify\n"
           "\n";

    // External symbols
    out << "; External symbols\n";
    for(auto i : sl.ext.map())
        out << " .global " << i.first << "\n";

    // Render the tables first so they can be grouped by address page.
    struct table_item
    {
        const statemachine *sm;
        std::string text;
        size_t size;
    };
    std::vector<table_item> tables;
    for(auto &sm : sl.sms)
    {
        std::ostringstream buf;
        asm_emit a(buf, *sm.second);
        a.print();
        tables.push_back({sm.second.get(), buf.str(), a.byte_size()});
    }

    // Group state tables so all starts in a 16-table group fit within one
    // 256-byte window.  Each group stores its base address and one offset
    // byte per table instead of a two-byte address per table.
    int start_id = sl.ext.next();
    int ntables = (int) tables.size();
    std::vector<int> order, entry_group, group_first;
    int first_group = 0, ngroups = 0;
    if(ntables)
    {
        first_group = start_id >> 4;
        int last_group = (start_id + ntables - 1) >> 4;
        ngroups = last_group - first_group + 1;
        std::vector<int> slots(ngroups, 0);
        for(int i = 0; i < ntables; i++)
            slots[((start_id + i) >> 4) - first_group]++;

        std::vector<int> by_size(ntables);
        std::iota(by_size.begin(), by_size.end(), 0);
        std::sort(by_size.begin(), by_size.end(), [&](int a, int b) {
            if(tables[a].size != tables[b].size)
                return tables[a].size > tables[b].size;
            return tables[a].sm->name() < tables[b].sm->name();
        });

        std::vector<int> last(ngroups), load(ngroups, 0), left(ngroups);
        std::vector<std::vector<int>> nonlast(ngroups);
        for(int g = 0; g < ngroups; g++)
        {
            last[g] = by_size[g];
            left[g] = slots[g] - 1;
        }
        for(int k = ngroups; k < ntables; k++)
        {
            int idx = by_size[k];
            int best = -1;
            for(int g = 0; g < ngroups; g++)
                if(left[g] > 0 && (best < 0 || load[g] < load[best]))
                    best = g;
            if(best < 0)
            {
                std::cerr << "syntax: cannot pack parser tables.\n";
                return false;
            }
            nonlast[best].push_back(idx);
            load[best] += tables[idx].size;
            left[best]--;
        }
        for(int g = 0; g < ngroups; g++)
        {
            if(load[g] > 255)
            {
                std::cerr << "syntax: parser table group too large.\n";
                return false;
            }
            std::sort(nonlast[g].begin(), nonlast[g].end(), [&](int a, int b) {
                return tables[a].sm->name() < tables[b].sm->name();
            });
            group_first.push_back((int) order.size());
            for(int idx : nonlast[g])
            {
                order.push_back(idx);
                entry_group.push_back(g);
            }
            order.push_back(last[g]);
            entry_group.push_back(g);
        }
    }

    // State machine symbol IDs
    out << "\n"
           "; State Machine IDs\n";
    int n = 128;
    for(auto i : sl.ext.map())
    {
        i.second = n++;
        out << "SMB_" << i.first << "\t= " << i.second << "\n";
    }
    out << "\nSMB_STATE_START\t= " << sl.ext.next() << "\n\n";

    int ns = sl.ext.next();
    for(int idx : order)
        out << "SMB_" << tables[idx].sm->name() << "\t= " << ns++ << "\n";

    // Emit array with addresses
    out << "\n"
           "; Address of State Machine tables\n"
           "\n"
           "SM_TABLE_ADDR:\n";
    for(auto i : sl.ext.map())
        out << "\t.word " << i.first << " - 1\n";
    if(ntables)
    {
        out << "SM_STATE_GROUP0\t= " << first_group << "\n";
        out << "SM_STATE_BASE_LO:\n";
        for(int g = 0; g < ngroups; g++)
            out << "\t.byte <(" << tables[order[group_first[g]]].sm->name()
                << " - 1)\n";
        out << "SM_STATE_BASE_HI:\n";
        for(int g = 0; g < ngroups; g++)
            out << "\t.byte >(" << tables[order[group_first[g]]].sm->name()
                << " - 1)\n";
        out << "SM_STATE_LO:\n";
        for(size_t pos = 0; pos < order.size(); pos++)
        {
            const auto &name = tables[order[pos]].sm->name();
            const auto &base =
                tables[order[group_first[entry_group[pos]]]].sm->name();
            out << "\t.byte " << name << " - " << base << "\n";
        }
    }

    // Emit state machine tables
    out << "\n"
           "; State machine tables\n";

    for(int idx : order)
        out << tables[idx].text;

    return true;
}
