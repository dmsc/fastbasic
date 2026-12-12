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

// peephole-dsl.cc: Load peephole rules from compiler data files.
#include "peephole-dsl.h"
#include "os.h"
#include "peephole-handlers.h"
#include "synt-preproc.h"
#include <fstream>
#include <map>
#include <sstream>
#include <stdexcept>

using namespace peephole_dsl;

namespace
{
struct rule_data
{
    std::string pattern;
    std::string replacement;
    bool has_replacement = false;
    std::string action;
    std::string guard;
    std::string when;
    int native_mode = 1; // 0 = auto, 1 = yes (default), 2 = no
    std::string file;
    int line = 0;
};

std::string trim(std::string s)
{
    auto a = s.find_first_not_of(" \t\r\n");
    if(a == std::string::npos)
        return std::string();
    auto b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

bool starts_with(const std::string &s, const std::string &p)
{
    return s.size() >= p.size() && s.compare(0, p.size(), p) == 0;
}

struct capture_info
{
    char type;
    int slot;
};

bool parse_when(const rule_data &d, const peep_pattern &pat,
                peephole_guard_fn &cond, std::string &native,
                std::string &error)
{
    struct term
    {
        peephole_guard_fn fn;
        std::string a, op, b;
        char type_a = 0, type_b = 0;
        int slot_a = -1, slot_b = -1;
        bool b_number = false;
        int value = 0;
    };

    std::map<std::string, capture_info> caps;
    int slot = 0;
    for(auto &i : pat.describe())
        if(i.type != 't' && !i.name.empty() &&
           caps.find(i.name) == caps.end())
            caps[i.name] = {i.type, slot++};

    auto is_numeric = [](char t) {
        return t == 'w' || t == 'c' || t == 'b';
    };
    auto is_varn = [](char t) { return t == 'v'; };
    auto is_label = [](char t) { return t == 'l' || t == 'L'; };

    std::istringstream in(d.when);
    std::vector<term> terms;
    std::vector<std::string> joins;

    for(;;)
    {
        std::string a, op, b;
        if(!(in >> a >> op >> b))
        {
            error = d.file + ":" + std::to_string(d.line) +
                    ": expected 'when <capture> <op> <value>'";
            return false;
        }

        term t;
        t.a = a;
        t.op = op;
        t.b = b;

        auto ca = caps.find(a);
        if(ca == caps.end())
        {
            error = d.file + ":" + std::to_string(d.line) +
                    ": unknown capture '" + a + "' in when expression";
            return false;
        }
        t.type_a = ca->second.type;
        t.slot_a = ca->second.slot;

        bool b_is_number = false;
        int value = 0;
        try
        {
            size_t pos = 0;
            value = std::stoi(b, &pos, 0);
            if(pos == b.size())
                b_is_number = true;
        }
        catch(...)
        {
        }

        if(b_is_number)
        {
            if(!is_numeric(t.type_a))
            {
                error = d.file + ":" + std::to_string(d.line) +
                        ": when comparison needs a numeric capture";
                return false;
            }
            t.b_number = true;
            t.value = value;
            if(op == "==")
                t.fn = [a, value](const peep_match &m) {
                    return m.word(a) == value;
                };
            else if(op == "!=")
                t.fn = [a, value](const peep_match &m) {
                    return m.word(a) != value;
                };
            else if(op == "<")
                t.fn = [a, value](const peep_match &m) {
                    return m.word(a) < value;
                };
            else if(op == "<=")
                t.fn = [a, value](const peep_match &m) {
                    return m.word(a) <= value;
                };
            else if(op == ">")
                t.fn = [a, value](const peep_match &m) {
                    return m.word(a) > value;
                };
            else if(op == ">=")
                t.fn = [a, value](const peep_match &m) {
                    return m.word(a) >= value;
                };
            else
            {
                error = d.file + ":" + std::to_string(d.line) +
                        ": unsupported when operator '" + op + "'";
                return false;
            }
        }
        else
        {
            auto cb = caps.find(b);
            if(cb == caps.end())
            {
                error = d.file + ":" + std::to_string(d.line) +
                        ": unknown capture '" + b + "' in when expression";
                return false;
            }
            t.type_b = cb->second.type;
            t.slot_b = cb->second.slot;

            if(is_varn(t.type_a) && is_varn(t.type_b) && op == "==")
                t.fn = [a, b](const peep_match &m) {
                    return m.varn(a) == m.varn(b);
                };
            else if(is_label(t.type_a) && is_label(t.type_b) && op == "==")
                t.fn = [a, b](const peep_match &m) {
                    return m.text(a) == m.text(b);
                };
            else if(is_numeric(t.type_a) && is_numeric(t.type_b) &&
                    op == "==")
                t.fn = [a, b](const peep_match &m) {
                    return m.word(a) == m.word(b);
                };
            else
            {
                error = d.file + ":" + std::to_string(d.line) +
                        ": unsupported when expression";
                return false;
            }
        }

        terms.push_back(std::move(t));

        std::string join;
        if(!(in >> join))
            break;
        if(join != "and" && join != "or")
        {
            error = d.file + ":" + std::to_string(d.line) +
                    ": expected 'and' or 'or' in when expression";
            return false;
        }
        joins.push_back(join);
    }

    std::vector<std::vector<peephole_guard_fn>> groups(1);
    for(size_t i = 0; i < terms.size(); i++)
    {
        groups.back().push_back(terms[i].fn);
        if(i < joins.size() && joins[i] == "or")
            groups.emplace_back();
    }

    if(groups.size() == 1 && groups[0].size() == 1)
        cond = groups[0][0];
    else
    {
        auto gs = groups;
        cond = [gs](const peep_match &m) {
            for(auto &g : gs)
            {
                bool all = true;
                for(auto &f : g)
                    if(!f(m))
                    {
                        all = false;
                        break;
                    }
                if(all)
                    return true;
            }
            return false;
        };
    }

    auto term_eq = [](const term &t, char type, int slot, int value) {
        return t.b_number && t.op == "==" && t.type_a == type &&
               t.slot_a == slot && t.value == value;
    };
    auto term_var_eq = [&](const term &t, int s1, int s2) {
        return !t.b_number && t.op == "==" && is_varn(t.type_a) &&
               is_varn(t.type_b) &&
               ((t.slot_a == s1 && t.slot_b == s2) ||
                (t.slot_a == s2 && t.slot_b == s1));
    };
    auto term_label_eq = [&](const term &t, int s1, int s2) {
        return !t.b_number && t.op == "==" && is_label(t.type_a) &&
               is_label(t.type_b) &&
               ((t.slot_a == s1 && t.slot_b == s2) ||
                (t.slot_a == s2 && t.slot_b == s1));
    };
    auto term_range = [&](const term &t, const char *op, int value, int slot) {
        return t.b_number && t.op == op && t.slot_a == slot &&
               is_numeric(t.type_a) && t.value == value;
    };

    if(terms.size() == 1)
    {
        auto &t = terms[0];
        if(t.b_number && t.slot_a == 0)
        {
            if(t.op == "==" &&
               (t.value == 0 || t.value == 1 || t.value == 2 ||
                t.value == 4 || t.value == 256))
                native = "guard_w0_eq_" + std::to_string(t.value);
            else if(t.op == "!=" && t.value == 0)
                native = "guard_w0_ne_0";
            else if(t.op == ">" && t.value == 255)
                native = "guard_w0_gt_255";
        }
        else if(term_var_eq(t, 0, 1))
            native = "guard_v0_v1";
        else if(term_label_eq(t, 0, 1))
            native = "guard_l0_eq_l1";
        return true;
    }

    if(terms.size() == 2 && joins[0] == "and")
    {
        if(term_eq(terms[0], 'w', 0, 1) && term_var_eq(terms[1], 1, 2))
            native = "guard_w0_1_v1_v2";
        else if(term_eq(terms[0], 'w', 1, 1) && term_var_eq(terms[1], 0, 2))
            native = "guard_w1_1_v0_v2";
        else if(term_eq(terms[0], 'w', 2, 1) && term_var_eq(terms[1], 0, 1))
            native = "guard_w2_1_v0_v1";
        else if(term_eq(terms[0], 'w', 1, 0) &&
                term_label_eq(terms[1], 0, 2))
            native = "guard_v1_zero_l0_eq_l2";
        else if(term_range(terms[0], ">=", 0, 0) &&
                term_range(terms[1], "<=", 255, 0))
            native = "guard_w0_byte";
        else if(term_range(terms[0], "<=", 255, 0) &&
                term_range(terms[1], ">=", 0, 0))
            native = "guard_w0_byte";
    }

    return true;
}

bool finish_rule(const rule_data &d, phase &ph, std::string &error)
{
    if(d.pattern.empty())
    {
        error = d.file + ":" + std::to_string(d.line) + ": empty rule";
        return false;
    }
    if(!d.has_replacement && d.action.empty())
    {
        error = d.file + ":" + std::to_string(d.line) +
                ": rule needs a replacement or an action";
        return false;
    }
    if(d.has_replacement && !d.action.empty())
    {
        error = d.file + ":" + std::to_string(d.line) +
                ": rule cannot have both a replacement and an action";
        return false;
    }

    peephole_guard_fn cond;
    std::string action_name = d.action;
    std::string guard_name = d.guard;
    if(!d.when.empty())
    {
        if(!d.guard.empty())
        {
            error = d.file + ":" + std::to_string(d.line) +
                    ": rule cannot have both guard and when";
            return false;
        }
        try
        {
            peep_pattern pat(d.pattern);
            if(!parse_when(d, pat, cond, guard_name, error))
                return false;
        }
        catch(std::exception &e)
        {
            error = d.file + ":" + std::to_string(d.line) + ": " + e.what();
            return false;
        }
    }
    else if(!d.guard.empty())
    {
        auto &g = peephole_guards();
        auto it = g.find(d.guard);
        if(it == g.end())
        {
            error = d.file + ":" + std::to_string(d.line) +
                    ": unknown host guard '" + d.guard + "'";
            return false;
        }
        cond = it->second;
    }

    bool native_supported = true;
    if(d.native_mode == 2)
        native_supported = false;
    else if(d.native_mode == 0 &&
            ((!d.guard.empty() || !d.when.empty()) && guard_name.empty()))
    {
        // A guard without a native counterpart is host-only unless the rule
        // explicitly says otherwise.
        native_supported = false;
    }

    try
    {
        if(!d.action.empty())
        {
            auto &a = peephole_actions();
            auto it = a.find(d.action);
            if(it == a.end())
            {
                error = d.file + ":" + std::to_string(d.line) +
                        ": unknown host action '" + d.action + "'";
                return false;
            }
            ph.rules.emplace_back(peep_rule(d.pattern, it->second, cond),
                                  action_name, guard_name, d.replacement,
                                  d.when, native_supported, d.native_mode,
                                  d.file, d.line);
        }
        else
        {
            ph.rules.emplace_back(peep_rule(d.pattern, d.replacement, cond),
                                  action_name, guard_name, d.replacement,
                                  d.when, native_supported, d.native_mode,
                                  d.file, d.line);
        }
    }
    catch(std::exception &e)
    {
        error = d.file + ":" + std::to_string(d.line) + ": " + e.what();
        return false;
    }
    return true;
}
} // namespace

const std::vector<std::string> &peephole_dsl::phase_names()
{
    static const std::vector<std::string> names = {
        "expand-push", "expand-number", "mc-pre",     "label-target",
        "iochn",       "main",          "print-char", "shorten-number",
        "fold-push",   "fold-saddr",
    };
    return names;
}

const phase *peephole_dsl::find_phase(const program &p, const std::string &name)
{
    for(auto &ph : p.phases)
        if(ph.name == name)
            return &ph;
    return nullptr;
}

bool peephole_dsl::load(const std::vector<std::string> &files,
                        const std::vector<std::string> &search_path, bool mc,
                        program &out, std::string &error)
{
    out.phases.clear();
    out.loaded = false;
    for(auto &n : phase_names())
        out.phases.emplace_back(n);

    if(files.empty())
        return true;
    out.loaded = true;

    syntax::preproc pre;
    pre.add_def(mc ? "MC" : "BYTECODE");

    for(auto &name : files)
    {
        std::string path = os::search_path(search_path, name);
        std::ifstream ifile(path);
        if(!ifile.is_open())
        {
            error = "can't open peephole file: '" + name + "'";
            return false;
        }
        auto data = pre.read_input(ifile);
        std::istringstream in(data);
        std::string line;
        int line_no = 0;

        phase *cur_phase = nullptr;
        rule_data cur;
        bool in_rule = false;

        while(std::getline(in, line))
        {
            line_no++;
            std::string s = trim(line);
            if(s.empty() || s[0] == '#')
                continue;

            if(starts_with(s, "phase "))
            {
                if(in_rule)
                {
                    if(!finish_rule(cur, *cur_phase, error))
                        return false;
                    in_rule = false;
                }
                std::string pn = trim(s.substr(6));
                cur_phase = nullptr;
                for(auto &ph : out.phases)
                    if(ph.name == pn)
                        cur_phase = &ph;
                if(!cur_phase)
                {
                    error = name + ":" + std::to_string(line_no) +
                            ": unknown phase '" + pn + "'";
                    return false;
                }
                continue;
            }

            if(starts_with(s, "rule "))
            {
                if(!cur_phase)
                {
                    error = name + ":" + std::to_string(line_no) +
                            ": rule outside a phase";
                    return false;
                }
                if(in_rule && !finish_rule(cur, *cur_phase, error))
                    return false;
                cur = rule_data();
                cur.pattern = trim(s.substr(5));
                cur.file = name;
                cur.line = line_no;
                in_rule = true;
                continue;
            }

            if(!in_rule)
            {
                error = name + ":" + std::to_string(line_no) +
                        ": expected 'phase' or 'rule'";
                return false;
            }

            if(starts_with(s, "=>"))
            {
                if(cur.has_replacement || !cur.action.empty())
                {
                    error = name + ":" + std::to_string(line_no) +
                            ": duplicate or conflicting replacement";
                    return false;
                }
                cur.replacement = trim(s.substr(2));
                cur.has_replacement = true;
            }
            else if(starts_with(s, "action "))
            {
                if(!cur.action.empty())
                {
                    error = name + ":" + std::to_string(line_no) +
                            ": duplicate action";
                    return false;
                }
                cur.action = trim(s.substr(7));
                if(cur.action.empty() ||
                   cur.action.find(" native:") != std::string::npos)
                {
                    error = name + ":" + std::to_string(line_no) +
                            ": invalid action; host and native handlers must "
                            "use the same name";
                    return false;
                }
            }
            else if(starts_with(s, "guard "))
            {
                if(!cur.guard.empty())
                {
                    error = name + ":" + std::to_string(line_no) +
                            ": duplicate guard";
                    return false;
                }
                cur.guard = trim(s.substr(6));
                if(cur.guard.empty() ||
                   cur.guard.find(" native:") != std::string::npos)
                {
                    error = name + ":" + std::to_string(line_no) +
                            ": invalid guard; host and native handlers must "
                            "use the same name";
                    return false;
                }
            }
            else if(starts_with(s, "when "))
            {
                if(!cur.when.empty())
                {
                    error = name + ":" + std::to_string(line_no) +
                            ": duplicate when";
                    return false;
                }
                cur.when = trim(s.substr(5));
                if(cur.when.empty() ||
                   cur.when.find(" native:") != std::string::npos)
                {
                    error = name + ":" + std::to_string(line_no) +
                            ": invalid when";
                    return false;
                }
            }
            else if(starts_with(s, "native "))
            {
                std::string v = trim(s.substr(7));
                if(v == "yes")
                    cur.native_mode = 1;
                else if(v == "no")
                    cur.native_mode = 2;
                else if(v == "auto")
                    cur.native_mode = 0;
                else
                {
                    error = name + ":" + std::to_string(line_no) +
                            ": expected 'native yes', 'native no' or 'native auto'";
                    return false;
                }
            }
            else
            {
                error = name + ":" + std::to_string(line_no) +
                        ": unknown attribute '" + s + "'";
                return false;
            }
        }

        if(in_rule && !finish_rule(cur, *cur_phase, error))
            return false;
    }
    return true;
}
