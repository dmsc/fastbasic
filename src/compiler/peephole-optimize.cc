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

// peephole-optimize.cc: Analyze and optimize the loaded peephole rules.
#include "peephole-optimize.h"
#include "mc-handler-ids.h"
#include "peephole-dsl.h"
#include "peephole-patterns.h"
#include <algorithm>
#include <map>
#include <set>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

namespace
{
using rule = peephole_dsl::rule;
using phase = peephole_dsl::phase;
using program = peephole_dsl::program;

std::string replacement_key(const rule &r)
{
    if(r.value.action)
        return "action:" + r.action_name;

    std::string out = "=>";
    for(auto &i : r.value.replacement)
    {
        if(i.capture)
        {
            if(i.mode == 'n')
            {
                out += " #" + i.value;
                continue;
            }
            out += " $" + i.value;
            if(i.mode)
            {
                out += ":";
                out += i.mode;
            }
        }
        else
            out += " " + i.value;
    }
    return out;
}

std::string guard_key(const rule &r)
{
    if(!r.when_text.empty())
        return "when " + r.when_text;
    if(!r.guard_name.empty())
        return "guard " + r.guard_name;
    return std::string();
}

std::string semantic_key(const phase &ph, const rule &r)
{
    return ph.name + '\x1f' + r.value.pattern.source_text() + '\x1f' +
           replacement_key(r) + '\x1f' + guard_key(r);
}

std::string pattern_key(const phase &ph, const rule &r)
{
    return ph.name + '\x1f' + r.value.pattern.source_text();
}

std::string location(const rule &r)
{
    return r.source + ":" + std::to_string(r.line);
}

std::string describe_rule(const rule &r)
{
    std::ostringstream out;
    if(r.value.action)
        out << "action " << r.action_name;
    else
    {
        auto repl = replacement_key(r);
        if(repl == "=>")
            out << "=> (empty)";
        else
            out << repl;
    }
    if(!r.when_text.empty())
        out << " when " << r.when_text;
    else if(!r.guard_name.empty())
        out << " guard " << r.guard_name;

    if(!r.native_supported)
        out << (r.native_mode == 2 ? " [native no]" : " [host-only]");
    else if(r.native_mode == 0)
        out << " [native auto]";
    return out.str();
}

bool has_label(const char *const *labels, size_t count, const std::string &name)
{
    for(size_t i = 0; i < count; i++)
        if(name == labels[i])
            return true;
    return false;
}

struct native_issue
{
    std::string text;
    bool host_only = false;
};

// Return why the native generator cannot encode this rule, or an empty issue
// when it can.  This repeats the checks done by the native table generator so
// the report can point at rules that would fail there.
native_issue native_unsupported_reason(const phase &ph, const rule &r)
{
    auto items = r.value.pattern.describe();
    if(items.empty() || items[0].type != 't')
        return {"pattern does not start with a literal token", true};

    bool allow_string = r.action_name == "action_print_char_string";
    for(auto &i : items)
    {
        if(i.type == 'a')
            return {"uses %a captures", true};
        if(i.type == 's' && !allow_string)
            return {"uses %s captures", true};
        if(i.type == 't' && i.value == "TOK_END")
            return {"matches the TOK_END sentinel", false};
    }

    if(ph.name == "main" &&
       (r.value.pattern.source_text() ==
            "TOK_CJUMP %l:from TOK_JUMP %l:to %L:end" ||
        r.value.pattern.source_text() ==
            "TOK_CNJUMP %l:from TOK_JUMP %l:to %L:end"))
        return {"native matcher cannot encode this label guard", true};

    std::map<std::string, int> slots;
    int slot_count = 0;
    for(auto &i : items)
        if(i.type != 't' && !i.name.empty() &&
           slots.find(i.name) == slots.end())
            slots[i.name] = slot_count++;
    if(slot_count > 8)
        return {"more than eight capture slots", false};

    int pattern_bytes = 0;
    for(auto &i : items)
    {
        switch(i.type)
        {
        case 't':
        case 'w':
        case 'W':
        case 'v': pattern_bytes += 1; break;
        case 'l': pattern_bytes += slots[i.name] < 3 ? 1 : 2; break;
        case 'c':
        case 'b':
        case 'B':
        case 'L':
        case 's':
        case 'K': pattern_bytes += 2; break;
        case 'e': pattern_bytes += 3; break;
        default: break;
        }
    }

    int replacement_bytes = 0;
    if(!r.value.action)
        for(auto &i : r.value.replacement)
            replacement_bytes += i.capture ? 2 : 1;

    int total_bytes = pattern_bytes + replacement_bytes +
                      (r.value.condition ? 2 : 0) +
                      (r.value.action ? 2 : 0) +
                      (ph.name == "main" ? 0 : 1);
    if(total_bytes > 31)
        return {"rule does not fit in 31 bytes", false};

    if(r.value.action &&
       !has_label(mc_action_labels,
                  sizeof(mc_action_labels) / sizeof(mc_action_labels[0]),
                  r.action_name))
        return {"unknown native action '" + r.action_name + "'", false};
    if(r.value.condition &&
       (r.guard_name.empty() ||
        !has_label(mc_guard_labels,
                   sizeof(mc_guard_labels) / sizeof(mc_guard_labels[0]),
                   r.guard_name)))
        return {r.guard_name.empty() ? "guard has no native handler"
                                     : "unknown native guard '" + r.guard_name +
                                           "'",
                false};
    return {};
}

struct transform_stats
{
    unsigned duplicates_removed = 0;
    unsigned metadata_merged = 0;
    unsigned metadata_unmerged = 0;
    unsigned shadowed_removed = 0;
    unsigned native_no_inferred = 0;
};

void infer_native_no(program &rules, transform_stats &stats,
                     std::vector<std::string> &lines)
{
    for(auto &ph : rules.phases)
    {
        for(auto &r : ph.rules)
        {
            if(!r.native_supported || r.native_mode == 2)
                continue;
            auto issue = native_unsupported_reason(ph, r);
            if(issue.text.empty() || !issue.host_only)
                continue;
            r.native_supported = false;
            stats.native_no_inferred++;
            lines.push_back(location(r) + ": " + issue.text + ": " +
                            describe_rule(r));
        }
    }
}

void merge_duplicate_rules(program &rules, transform_stats &stats,
                           std::vector<std::string> &unmerged)
{
    const size_t none = std::string::npos;
    for(auto &ph : rules.phases)
    {
        std::map<std::string, std::vector<size_t>> groups;
        for(size_t i = 0; i < ph.rules.size(); i++)
            groups[semantic_key(ph, ph.rules[i])].push_back(i);

        std::vector<bool> in_group(ph.rules.size(), false);
        for(auto &g : groups)
            if(g.second.size() > 1)
                for(auto i : g.second)
                    in_group[i] = true;

        std::vector<bool> remove(ph.rules.size(), false);
        for(auto &g : groups)
        {
            auto &idx = g.second;
            if(idx.size() < 2)
                continue;

            size_t first = idx.front();
            size_t first_native = none;
            for(auto i : idx)
                if(ph.rules[i].native_supported)
                {
                    first_native = i;
                    break;
                }

            if(ph.rules[first].native_supported)
            {
                // The earliest rule already represents both compilers.
                for(size_t k = 1; k < idx.size(); k++)
                {
                    remove[idx[k]] = true;
                    stats.duplicates_removed++;
                }
            }
            else if(first_native != none)
            {
                // The earliest rule is host-only and a later one is native.
                // Keeping the later rule is safe only when every rule between
                // them belongs to this same group and is also removed.
                bool adjacent = true;
                for(size_t i = first + 1; i < first_native; i++)
                    if(!in_group[i])
                    {
                        adjacent = false;
                        break;
                    }

                if(adjacent)
                {
                    remove[first] = true;
                    stats.metadata_merged++;
                }
                else
                {
                    stats.metadata_unmerged++;
                    unmerged.push_back(location(ph.rules[first]) + " and " +
                                       location(ph.rules[first_native]) +
                                       ": " + describe_rule(ph.rules[first]));
                }
                for(size_t k = 1; k < idx.size(); k++)
                {
                    if(idx[k] == first_native)
                        continue;
                    remove[idx[k]] = true;
                    stats.duplicates_removed++;
                }
            }
            else
            {
                // No native rule in the group, keep the earliest one.
                for(size_t k = 1; k < idx.size(); k++)
                {
                    remove[idx[k]] = true;
                    stats.duplicates_removed++;
                }
            }
        }

        bool changed = false;
        for(auto v : remove)
            changed = changed || v;
        if(!changed)
            continue;

        std::vector<rule> kept;
        kept.reserve(ph.rules.size());
        for(size_t i = 0; i < ph.rules.size(); i++)
            if(!remove[i])
                kept.push_back(std::move(ph.rules[i]));
        ph.rules = std::move(kept);
    }
}

void drop_shadowed_rules(program &rules, transform_stats &stats)
{
    for(auto &ph : rules.phases)
    {
        std::vector<rule> kept;
        kept.reserve(ph.rules.size());
        for(auto &r : ph.rules)
        {
            bool shadowed = false;
            if(!r.value.action && !r.value.condition)
            {
                for(auto &e : kept)
                {
                    if(e.value.action || e.value.condition)
                        continue;
                    if(e.native_supported != r.native_supported)
                        continue;
                    if(e.value.pattern.source_text() !=
                       r.value.pattern.source_text())
                        continue;
                    if(replacement_key(e) != replacement_key(r))
                        continue;
                    shadowed = true;
                    break;
                }
            }
            if(shadowed)
                stats.shadowed_removed++;
            else
                kept.push_back(std::move(r));
        }
        ph.rules = std::move(kept);
    }
}
} // namespace

peephole_dsl::optimize_result
peephole_dsl::optimize(program &rules, const optimize_options &options)
{
    optimize_result result;
    if(!rules.loaded)
    {
        if(options.report)
            result.report = "Peephole rule analysis: no rules loaded\n";
        return result;
    }

    for(auto &ph : rules.phases)
        result.rules += ph.rules.size();
    if(!options.report)
    {
        // The transforms do not need the human-readable analysis.
        transform_stats stats;
        std::vector<std::string> lines;
        infer_native_no(rules, stats, lines);
        merge_duplicate_rules(rules, stats, lines);
        drop_shadowed_rules(rules, stats);
        result.duplicates_removed = stats.duplicates_removed;
        result.metadata_merged = stats.metadata_merged;
        result.metadata_unmerged = stats.metadata_unmerged;
        result.shadowed_removed = stats.shadowed_removed;
        result.native_no_inferred = stats.native_no_inferred;
        return result;
    }

    std::vector<std::string> duplicate_lines;
    for(auto &ph : rules.phases)
    {
        std::map<std::string, const rule *> first;
        for(auto &r : ph.rules)
        {
            auto key = semantic_key(ph, r);
            auto it = first.find(key);
            if(it == first.end())
                first.emplace(std::move(key), &r);
            else
                duplicate_lines.push_back(location(r) + ": duplicate of " +
                                          location(*it->second) + ": " +
                                          describe_rule(r));
        }
    }
    result.exact_duplicates = duplicate_lines.size();

    struct pattern_group
    {
        std::string pattern;
        std::vector<const rule *> rules;
    };
    std::vector<pattern_group> pattern_groups;
    for(auto &ph : rules.phases)
    {
        std::map<std::string, size_t> index;
        for(auto &r : ph.rules)
        {
            auto key = pattern_key(ph, r);
            auto it = index.find(key);
            if(it == index.end())
            {
                index.emplace(std::move(key), pattern_groups.size());
                pattern_groups.push_back({r.value.pattern.source_text(), {&r}});
            }
            else
                pattern_groups[it->second].rules.push_back(&r);
        }
    }
    std::vector<std::string> same_pattern_blocks;
    for(auto &g : pattern_groups)
    {
        if(g.rules.size() < 2)
            continue;
        std::set<std::string> variants;
        for(auto *r : g.rules)
            variants.insert(replacement_key(*r) + '\x1f' + guard_key(*r));
        if(variants.size() < 2)
            continue;
        result.same_pattern_groups++;
        std::ostringstream block;
        block << "  " << g.pattern << "\n";
        for(auto *r : g.rules)
            block << "    " << location(*r) << ": " << describe_rule(*r)
                  << "\n";
        same_pattern_blocks.push_back(block.str());
    }

    std::vector<std::string> shadowed_lines;
    for(auto &ph : rules.phases)
    {
        for(size_t j = 0; j < ph.rules.size(); j++)
        {
            auto &later = ph.rules[j];
            for(size_t k = 0; k < j; k++)
            {
                auto &earlier = ph.rules[k];
                if(earlier.native_supported != later.native_supported)
                    continue;
                if(!guard_key(earlier).empty())
                    continue;
                if(earlier.value.pattern.source_text() !=
                   later.value.pattern.source_text())
                    continue;
                if(replacement_key(earlier) != replacement_key(later))
                    continue;
                if(semantic_key(ph, earlier) == semantic_key(ph, later))
                    continue; // reported as an exact duplicate
                shadowed_lines.push_back(location(later) + ": shadowed by " +
                                         location(earlier) + ": " +
                                         describe_rule(later));
                break;
            }
        }
    }
    result.shadowed = shadowed_lines.size();

    std::vector<std::string> target_only_lines;
    std::string target_error;
    if(options.other_files && !options.other_files->empty() &&
       options.search_path)
    {
        program other;
        if(load(*options.other_files, *options.search_path, !options.mc, other,
                target_error) &&
           other.loaded)
        {
            std::map<std::string, int> other_rules;
            for(auto &ph : other.phases)
                for(auto &r : ph.rules)
                    other_rules[semantic_key(ph, r)]++;
            for(auto &ph : rules.phases)
            {
                for(auto &r : ph.rules)
                {
                    auto key = semantic_key(ph, r);
                    auto it = other_rules.find(key);
                    if(it != other_rules.end() && it->second > 0)
                        it->second--;
                    else
                        target_only_lines.push_back(location(r) + ": " +
                                                    describe_rule(r));
                }
            }
        }
        else
            target_error = target_error.empty() ? "cannot load other variant"
                                                : target_error;
    }
    result.target_only = target_only_lines.size();

    std::vector<std::string> unsupported_lines;
    for(auto &ph : rules.phases)
        for(auto &r : ph.rules)
        {
            if(!r.native_supported)
                continue;
            auto issue = native_unsupported_reason(ph, r);
            if(!issue.text.empty())
                unsupported_lines.push_back(location(r) + ": " + issue.text +
                                            ": " + describe_rule(r));
        }
    result.native_unsupported = unsupported_lines.size();

    transform_stats stats;
    std::vector<std::string> inferred_lines;
    std::vector<std::string> unmerged_lines;
    infer_native_no(rules, stats, inferred_lines);
    merge_duplicate_rules(rules, stats, unmerged_lines);
    drop_shadowed_rules(rules, stats);
    result.duplicates_removed = stats.duplicates_removed;
    result.metadata_merged = stats.metadata_merged;
    result.metadata_unmerged = stats.metadata_unmerged;
    result.shadowed_removed = stats.shadowed_removed;
    result.native_no_inferred = stats.native_no_inferred;

    unsigned final_rules = 0;
    for(auto &ph : rules.phases)
        final_rules += ph.rules.size();

    std::ostringstream out;
    out << "Peephole rule analysis (" << (options.mc ? "MC" : "bytecode")
        << " variant)\n";
    out << "  rules: " << result.rules << "\n";
    out << "  rules after transforms: " << final_rules << "\n";
    out << "  exact duplicate rules: " << result.exact_duplicates << "\n";
    out << "  same-pattern groups with different guards/actions: "
        << result.same_pattern_groups << "\n";
    out << "  shadowed rules: " << result.shadowed << "\n";
    out << "  target-only rules: " << result.target_only << "\n";
    out << "  native-unsupported rules without native no: "
        << result.native_unsupported << "\n";
    out << "\nTransforms:\n";
    out << "  exact duplicates removed: " << result.duplicates_removed
        << "\n";
    out << "  host/native duplicates merged: " << result.metadata_merged
        << "\n";
    out << "  host/native duplicates left in place: "
        << result.metadata_unmerged << "\n";
    out << "  shadowed rules removed: " << result.shadowed_removed << "\n";
    out << "  shadowed rules left in place: "
        << (result.shadowed - result.shadowed_removed) << "\n";
    out << "  native no inferred: " << result.native_no_inferred << "\n";

    out << "\nExact duplicate rules:\n";
    if(duplicate_lines.empty())
        out << "  (none)\n";
    for(auto &line : duplicate_lines)
        out << "  " << line << "\n";

    out << "\nSame pattern with different guards/actions:\n";
    if(same_pattern_blocks.empty())
        out << "  (none)\n";
    for(auto &block : same_pattern_blocks)
        out << block;

    out << "\nShadowed rules:\n";
    if(shadowed_lines.empty())
        out << "  (none)\n";
    for(auto &line : shadowed_lines)
        out << "  " << line << "\n";

    out << "\nTarget-only rules (not in the "
        << (options.mc ? "bytecode" : "MC") << " variant):\n";
    if(target_only_lines.empty())
        out << "  (none)\n";
    for(auto &line : target_only_lines)
        out << "  " << line << "\n";
    if(!target_error.empty())
        out << "  (other variant unavailable: " << target_error << ")\n";

    out << "\nNative-unsupported rules without native no:\n";
    if(unsupported_lines.empty())
        out << "  (none)\n";
    for(auto &line : unsupported_lines)
        out << "  " << line << "\n";

    out << "\nInferred native no:\n";
    if(inferred_lines.empty())
        out << "  (none)\n";
    for(auto &line : inferred_lines)
        out << "  " << line << "\n";

    out << "\nHost/native duplicates left in place:\n";
    if(unmerged_lines.empty())
        out << "  (none)\n";
    for(auto &line : unmerged_lines)
        out << "  " << line << "\n";

    result.report = out.str();
    return result;
}
