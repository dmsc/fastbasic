// Generated host peephole handlers for the v1 rule DSL.
// Temporary named wrappers around the original C++ rule lambdas.
#include "peephole-handlers.h"
#include "peephole-patterns.h"
#include <map>
#include <string>

namespace {

static bool can_retarget(const peep_match &m)
{
    auto it = m.state.tgt.find(m.text("target"));
    return it != m.state.tgt.end() && it->second != m.text("target");
}

static void retarget(const peep_match &m, peep_builder &b,
                     const char *jump, const char *ret)
{
    auto it = m.state.tgt.find(m.text("target"));
    if(it == m.state.tgt.end())
        return;
    if(it->second == "__TOK_RET__")
        b.tok(ret);
    else
    {
        b.tok(jump);
        b.symbol(it->second);
    }
}

static bool host_guard_mc_pre_0(const peep_match &m)
{ return m.varn("x") == m.varn("y"); }

static void host_action_label_target_0(const peep_match &m, peep_builder &b)
{
                retarget(m, b, "TOK_JUMP", "TOK_RET");
            }

static bool host_guard_label_target_0(const peep_match &m)
{ return can_retarget(m); }

static void host_action_label_target_1(const peep_match &m, peep_builder &b)
{
                retarget(m, b, "TOK_CJUMP", "TOK_CRET");
            }

static void host_action_label_target_2(const peep_match &m, peep_builder &b)
{
                retarget(m, b, "TOK_CNJUMP", "TOK_CNRET");
            }

static void host_action_iochn_0(const peep_match &m, peep_builder &b)
{
                m.state.ioch = 0;
                m.state.ioch_pending = false;
                b.keep();
            }

static void host_action_iochn_1(const peep_match &m, peep_builder &b)
{
                int x = m.word("x");
                if(x == m.state.ioch)
                    return;
                m.state.ioch = x;
                m.state.ioch_pending = true;
                b.keep();
            }

static void host_action_iochn_2(const peep_match &m, peep_builder &b)
{
                if(m.state.ioch_pending)
                    m.state.ioch_pending = false;
                else
                    m.state.ioch = -1;
                b.keep();
            }

static void host_action_main_0(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", -m.word("x"));
            }

static void host_action_main_1(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", 2 * m.word("x"));
            }

static void host_action_main_2(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", 256 * m.word("x"));
            }

static bool host_guard_main_3(const peep_match &m)
{ return m.word("x") == 256; }

static bool host_guard_main_4(const peep_match &m)
{ return m.word("x") == 4; }

static bool host_guard_main_5(const peep_match &m)
{ return m.word("x") == 2; }

static bool host_guard_main_6(const peep_match &m)
{ return m.word("x") == 1; }

static bool host_guard_main_8(const peep_match &m)
{ return m.word("x") == 0; }

static void host_action_main_13(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", m.word("x") + m.word("y"));
            }

static void host_action_main_14(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", m.word("x") - m.word("y"));
            }

static void host_action_main_19(const peep_match &m, peep_builder &b)
{
                b.write("TOK_BYTE_PUT %b", m.word("x"));
            }

static void host_action_main_21(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", m.word("x"));
                b.tok("TOK_NUM_POKE");
                b.raw(m, "a");
                b.tok("TOK_NUM_POKE");
                b.raw(m, "b");
            }

static bool host_guard_main_21(const peep_match &m)
{
                return (m.word("x") & 0xFF) == (m.word("y") & 0xFF);
            }

static void host_action_main_22(const peep_match &m, peep_builder &b)
{
                int x = m.word("x");
                if(x == m.state.print_color)
                    return;
                m.state.print_color = x;
                m.state.color_pending = true;
                b.keep();
            }

static bool host_guard_main_22(const peep_match &m)
{
                return m.text("color") == "PRINT_COLOR";
            }

static void host_action_main_23(const peep_match &m, peep_builder &b)
{
                if(m.state.color_pending)
                    m.state.color_pending = false;
                else
                    m.state.print_color = -1;
                b.keep();
            }

static void host_action_main_24(const peep_match &m, peep_builder &b)
{
                b.write("TOK_BYTE_PEEK %b", m.word("x"));
            }

static void peep_action_poke_byte_const(const peep_match &m, peep_builder &b)
{
                b.raw(m, "value");
                b.write("TOK_BYTE_POKE %b", m.word("a"));
            }

static void peep_action_poke_byte_symbolic(const peep_match &m, peep_builder &b)
{
                b.raw(m, "value");
                b.write("TOK_BYTE_POKE $a", m);
            }

static void host_action_main_28(const peep_match &m, peep_builder &b)
{
                b.raw(m, "value");
                b.write("TOK_NUM_POKE $a", m);
            }

static void host_action_main_29(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", m.word("x") * m.word("y"));
            }

static void host_action_main_30(const peep_match &m, peep_builder &b)
{
                int y = m.word("y");
                int v = y ? m.word("x") / y : (m.word("x") < 0 ? 1 : -1);
                b.write("TOK_NUM %w", v);
            }

static void host_action_main_31(const peep_match &m, peep_builder &b)
{
                int y = m.word("y");
                int v = y ? m.word("x") % y : m.word("x");
                b.write("TOK_NUM %w", v);
            }

static void host_action_main_32(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", m.word("x") & m.word("y"));
            }

static void host_action_main_33(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", m.word("x") | m.word("y"));
            }

static void host_action_main_34(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", m.word("x") ^ m.word("y"));
            }

static bool host_guard_main_40(const peep_match &m)
{
                           return m.word("one") == 1 && m.varn("x") == m.varn("y");
                       }

static bool host_guard_main_53(const peep_match &m)
{
                           return m.text("from") == m.text("end");
                       }

static bool host_guard_main_55(const peep_match &m)
{
                           return m.word("v") == 0 && m.text("from") == m.text("end");
                       }

static void host_action_main_59(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", m.word("x") ? 1 : 0);
            }

static void host_action_main_60(const peep_match &m, peep_builder &b)
{
                if(m.word("x"))
                {
                    b.write("TOK_JUMP $target", m);
                }
            }

static void host_action_main_61(const peep_match &m, peep_builder &b)
{
                if(!m.word("x"))
                {
                    b.write("TOK_JUMP $target", m);
                }
            }

static bool host_guard_main_74(const peep_match &m)
{
                return m.word("one") == 1 && m.varn("x") == m.varn("y");
            }

static void host_action_main_84(const peep_match &m, peep_builder &b)
{
                int x = m.word("x");
                if(x == 32637)
                    b.write("TOK_NUM %w TOK_BIT_OR TOK_COMP_0", 1);
                else
                    b.write("TOK_NUM %w TOK_LT", (x + 1) & 0xFFFF);
            }

static void host_action_main_85(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w TOK_STR_IDX", 255);
            }

static bool host_guard_main_85(const peep_match &m)
{ return m.word("x") > 255; }

static void host_action_main_86(const peep_match &m, peep_builder &b)
{
                int x = m.word("x");
                if(x == -32768)
                    b.write("TOK_NUM %w TOK_BIT_OR TOK_COMP_0", 1);
                else
                    b.write("TOK_NUM %w TOK_GT", (x - 1) & 0xFFFF);
            }

static bool host_guard_main_87(const peep_match &m)
{
                return m.text("target") == m.text("label");
            }

static bool host_guard_main_88(const peep_match &m)
{ return !m.is_label("dead"); }

static void host_action_main_92(const peep_match &m, peep_builder &b)
{
                b.write("TOK_CSTRING %s TOK_PRINT_STR",
                        m.text("s") + char(m.word("x") ^ m.state.print_color));
            }

static bool host_guard_main_92(const peep_match &m)
{
                return m.text("s").size() < 255 && m.state.print_color >= 0;
            }

static bool host_guard_main_93(const peep_match &m)
{
                return m.numeric("x") && m.text("s").size() < 255 &&
                       m.state.print_color >= 0;
            }

static void host_action_main_94(const peep_match &m, peep_builder &b)
{
                b.write("TOK_CSTRING %s TOK_PRINT_STR",
                        m.text("s1") + m.text("s2"));
            }

static bool host_guard_main_94(const peep_match &m)
{
                return m.text("s1").size() + m.text("s2").size() < 256;
            }

static void host_action_main_95(const peep_match &m, peep_builder &b)
{
                b.write("TOK_FOR_VAR $v", m);
                b.write("TOK_VAR_ADDR $v", m);
                b.tok("TOK_PUSH");
                b.raw(m, "init");
                b.write("TOK_VAR_STORE $v", m);
            }

static bool host_guard_main_105(const peep_match &m)
{
             return m.word("c") >= 0 && m.word("c") <= 255;
         }


static void host_action_main_128(const peep_match &m, peep_builder &b)
{
                b.write("TOK_NUM %w", (0x10000 - m.word("x")) & 0xFFFF);
                b.tok("TOK_ADD");
            }

static bool host_guard_main_128(const peep_match &m)
{ return m.word("x") != 0; }

static void host_action_print_char_0(const peep_match &m, peep_builder &b)
{
                m.state.print_color = m.word("x");
                m.state.color_pending = true;
                b.keep();
            }

static void host_action_print_char_2(const peep_match &m, peep_builder &b)
{
                for(char c : m.text("s"))
                    b.write("TOK_BYTE_PUT %b", c ^ m.state.print_color);
            }

static bool host_guard_print_char_2(const peep_match &m)
{
                return m.text("s").size() < 3 && m.state.print_color >= 0;
            }

static void host_action_shorten_number_2(const peep_match &m, peep_builder &b)
{
            b.write("TOK_BYTE %b", m.word("x"));
        }


static bool host_guard_shorten_number_2_2(const peep_match &m)
{ return m.word("x") == -1; }


// Generic slot-based handlers.  Capture slots follow pattern order, matching
// the native actions and guards.
static void peep_action_neg(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w", -m.word_at(0)); }

static void peep_action_ushl(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w", 2 * m.word_at(0)); }

static void peep_action_shl8(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w", 256 * m.word_at(0)); }

static void peep_action_add_num(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w", m.word_at(0) + m.word_at(1)); }

static void peep_action_sub(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w", m.word_at(0) - m.word_at(1)); }

static void peep_action_sub_neg(const peep_match &m, peep_builder &b)
{
    b.write("TOK_NUM %w", (0x10000 - m.word_at(0)) & 0xFFFF);
    b.tok("TOK_ADD");
}

static void peep_action_shorten_byte(const peep_match &m, peep_builder &b)
{ b.write("TOK_BYTE %b", m.word_at(0)); }

static void peep_action_put(const peep_match &m, peep_builder &b)
{ b.write("TOK_BYTE_PUT %b", m.word_at(0)); }

static void peep_action_peek(const peep_match &m, peep_builder &b)
{ b.write("TOK_BYTE_PEEK %b", m.word_at(0)); }

static void peep_action_str_idx(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w TOK_STR_IDX", 255); }

static void peep_action_mul(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w", m.word_at(0) * m.word_at(1)); }

static void peep_action_div(const peep_match &m, peep_builder &b)
{
    int y = m.word_at(1);
    int v = y ? m.word_at(0) / y : (m.word_at(0) < 0 ? 1 : -1);
    b.write("TOK_NUM %w", v);
}

static void peep_action_mod(const peep_match &m, peep_builder &b)
{
    int y = m.word_at(1);
    int v = y ? m.word_at(0) % y : m.word_at(0);
    b.write("TOK_NUM %w", v);
}

static void peep_action_and(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w", m.word_at(0) & m.word_at(1)); }

static void peep_action_or(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w", m.word_at(0) | m.word_at(1)); }

static void peep_action_xor(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w", m.word_at(0) ^ m.word_at(1)); }

static void peep_action_comp0(const peep_match &m, peep_builder &b)
{ b.write("TOK_NUM %w", m.word_at(0) ? 1 : 0); }

static void peep_action_num_cnjump(const peep_match &m, peep_builder &b)
{
    if(m.word_at(0))
    {
        b.tok("TOK_JUMP");
        b.symbol(m.text_at(1));
    }
}

static void peep_action_num_cjump(const peep_match &m, peep_builder &b)
{
    if(!m.word_at(0))
    {
        b.tok("TOK_JUMP");
        b.symbol(m.text_at(1));
    }
}

static void peep_action_gt_not(const peep_match &m, peep_builder &b)
{
    int x = m.word_at(0);
    if(x == 32637)
        b.write("TOK_NUM %w TOK_BIT_OR TOK_COMP_0", 1);
    else
        b.write("TOK_NUM %w TOK_LT", (x + 1) & 0xFFFF);
}

static void peep_action_lt_not(const peep_match &m, peep_builder &b)
{
    int x = m.word_at(0);
    if(x == -32768)
        b.write("TOK_NUM %w TOK_BIT_OR TOK_COMP_0", 1);
    else
        b.write("TOK_NUM %w TOK_GT", (x - 1) & 0xFFFF);
}

static void peep_action_keep(const peep_match &m, peep_builder &b)
{ b.keep(); }

static bool peep_guard_w0_eq_0(const peep_match &m) { return m.word_at(0) == 0; }
static bool peep_guard_w0_eq_1(const peep_match &m) { return m.word_at(0) == 1; }
static bool peep_guard_w0_eq_2(const peep_match &m) { return m.word_at(0) == 2; }
static bool peep_guard_w0_eq_4(const peep_match &m) { return m.word_at(0) == 4; }
static bool peep_guard_w0_eq_256(const peep_match &m) { return m.word_at(0) == 256; }
static bool peep_guard_w0_ne_0(const peep_match &m) { return m.word_at(0) != 0; }
static bool peep_guard_w0_gt_255(const peep_match &m) { return m.word_at(0) > 255; }
static bool peep_guard_w0_byte(const peep_match &m)
{ return m.word_at(0) >= 0 && m.word_at(0) <= 255; }

static bool peep_guard_v0_v1(const peep_match &m)
{ return m.varn_at(0) == m.varn_at(1); }

static bool peep_guard_array_self_update(const peep_match &m)
{
    return m.varn("i") == m.varn("i2") && m.varn("a") == m.varn("a2");
}

static bool peep_guard_w0_1_v1_v2(const peep_match &m)
{ return m.word_at(0) == 1 && m.varn_at(1) == m.varn_at(2); }

static bool peep_guard_w1_1_v0_v2(const peep_match &m)
{ return m.word_at(1) == 1 && m.varn_at(0) == m.varn_at(2); }

static bool peep_guard_w2_1_v0_v1(const peep_match &m)
{ return m.word_at(2) == 1 && m.varn_at(0) == m.varn_at(1); }

static bool peep_guard_w0_w2_low_eq(const peep_match &m)
{ return (m.word_at(0) & 0xFF) == (m.word_at(2) & 0xFF); }

static bool peep_guard_can_retarget(const peep_match &m)
{
    auto it = m.state.tgt.find(m.text_at(0));
    return it != m.state.tgt.end() && it->second != m.text_at(0);
}

static bool peep_guard_l0_eq_l1(const peep_match &m)
{ return m.text_at(0) == m.text_at(1); }

static bool peep_guard_v1_zero_l0_eq_l2(const peep_match &m)
{ return m.word_at(1) == 0 && m.text_at(0) == m.text_at(2); }

static bool peep_guard_b0_print_color(const peep_match &m)
{ return m.text_at(0) == "PRINT_COLOR"; }

static bool peep_guard_b1_print_color(const peep_match &m)
{ return m.text_at(1) == "PRINT_COLOR"; }

static bool peep_guard_str0_short_color(const peep_match &m)
{ return m.text_at(0).size() < 3 && m.state.print_color >= 0; }

} // namespace

const std::map<std::string, peephole_action_fn> &peephole_actions()
{
    static const std::map<std::string, peephole_action_fn> m = {
        {"host_action_label_target_0", host_action_label_target_0},
        {"host_action_label_target_1", host_action_label_target_1},
        {"host_action_label_target_2", host_action_label_target_2},
        {"host_action_iochn_0", host_action_iochn_0},
        {"host_action_iochn_1", host_action_iochn_1},
        {"host_action_iochn_2", host_action_iochn_2},
        {"host_action_main_0", host_action_main_0},
        {"host_action_main_1", host_action_main_1},
        {"host_action_main_2", host_action_main_2},
        {"host_action_main_13", host_action_main_13},
        {"host_action_main_14", host_action_main_14},
        {"host_action_main_19", host_action_main_19},
        {"host_action_main_21", host_action_main_21},
        {"host_action_main_22", host_action_main_22},
        {"host_action_main_23", host_action_main_23},
        {"host_action_main_24", host_action_main_24},
        {"action_poke_byte_const", peep_action_poke_byte_const},
        {"action_poke_byte_symbolic", peep_action_poke_byte_symbolic},
        {"host_action_main_28", host_action_main_28},
        {"host_action_main_29", host_action_main_29},
        {"host_action_main_30", host_action_main_30},
        {"host_action_main_31", host_action_main_31},
        {"host_action_main_32", host_action_main_32},
        {"host_action_main_33", host_action_main_33},
        {"host_action_main_34", host_action_main_34},
        {"host_action_main_59", host_action_main_59},
        {"host_action_main_60", host_action_main_60},
        {"host_action_main_61", host_action_main_61},
        {"host_action_main_84", host_action_main_84},
        {"host_action_main_85", host_action_main_85},
        {"host_action_main_86", host_action_main_86},
        {"host_action_main_92", host_action_main_92},
        {"host_action_main_94", host_action_main_94},
        {"host_action_main_95", host_action_main_95},
        {"host_action_main_128", host_action_main_128},
        {"host_action_print_char_0", host_action_print_char_0},
        {"host_action_print_char_2", host_action_print_char_2},
        {"host_action_shorten_number_2", host_action_shorten_number_2},

        {"action_add_num", peep_action_add_num},
        {"action_and", peep_action_and},
        {"action_comp0", peep_action_comp0},
        {"action_div", peep_action_div},
        {"action_for_var", host_action_main_95},
        {"action_gt_not", peep_action_gt_not},
        {"action_iochn", host_action_iochn_2},
        {"action_iochn_call", host_action_iochn_0},
        {"action_iochn_num", host_action_iochn_1},
        {"action_keep", peep_action_keep},
        {"action_lt_not", peep_action_lt_not},
        {"action_main_color", host_action_main_23},
        {"action_main_color_num", host_action_main_22},
        {"action_mod", peep_action_mod},
        {"action_mul", peep_action_mul},
        {"action_neg", peep_action_neg},
        {"action_num_cjump", peep_action_num_cjump},
        {"action_num_cnjump", peep_action_num_cnjump},
        {"action_num_poke_dedup", host_action_main_21},
        {"action_or", peep_action_or},
        {"action_peek", peep_action_peek},
        {"action_poke_num", host_action_main_28},
        {"action_print_char_string", host_action_print_char_2},
        {"action_print_color_num", host_action_print_char_0},
        {"action_put", peep_action_put},
        {"action_retarget_cjump", host_action_label_target_1},
        {"action_retarget_cnjump", host_action_label_target_2},
        {"action_retarget_jump", host_action_label_target_0},
        {"action_shl8", peep_action_shl8},
        {"action_shorten_byte", peep_action_shorten_byte},
        {"action_str_idx", peep_action_str_idx},
        {"action_sub", peep_action_sub},
        {"action_sub_neg", peep_action_sub_neg},
        {"action_ushl", peep_action_ushl},
        {"action_xor", peep_action_xor},
    };
    return m;
}

const std::map<std::string, peephole_guard_fn> &peephole_guards()
{
    static const std::map<std::string, peephole_guard_fn> m = {
        {"host_guard_mc_pre_0", host_guard_mc_pre_0},
        {"host_guard_label_target_0", host_guard_label_target_0},
        {"host_guard_main_3", host_guard_main_3},
        {"host_guard_main_4", host_guard_main_4},
        {"host_guard_main_5", host_guard_main_5},
        {"host_guard_main_6", host_guard_main_6},
        {"host_guard_main_8", host_guard_main_8},
        {"host_guard_main_21", host_guard_main_21},
        {"host_guard_main_22", host_guard_main_22},
        {"host_guard_main_40", host_guard_main_40},
        {"host_guard_main_53", host_guard_main_53},
        {"host_guard_main_55", host_guard_main_55},
        {"host_guard_main_74", host_guard_main_74},
        {"host_guard_main_85", host_guard_main_85},
        {"host_guard_main_87", host_guard_main_87},
        {"host_guard_main_88", host_guard_main_88},
        {"host_guard_main_92", host_guard_main_92},
        {"host_guard_main_93", host_guard_main_93},
        {"host_guard_main_94", host_guard_main_94},
        {"host_guard_main_105", host_guard_main_105},
        {"host_guard_main_128", host_guard_main_128},
        {"host_guard_print_char_2", host_guard_print_char_2},
        {"host_guard_shorten_number_2_2", host_guard_shorten_number_2_2},

        {"guard_b0_print_color", peep_guard_b0_print_color},
        {"guard_b1_print_color", peep_guard_b1_print_color},
        {"guard_can_retarget", peep_guard_can_retarget},
        {"guard_str0_short_color", peep_guard_str0_short_color},
        {"guard_v0_v1", peep_guard_v0_v1},
        {"guard_array_self_update", peep_guard_array_self_update},
        {"guard_w0_1_v1_v2", peep_guard_w0_1_v1_v2},
        {"guard_w0_eq_0", peep_guard_w0_eq_0},
        {"guard_w0_eq_1", peep_guard_w0_eq_1},
        {"guard_w0_eq_2", peep_guard_w0_eq_2},
        {"guard_w0_eq_256", peep_guard_w0_eq_256},
        {"guard_w0_eq_4", peep_guard_w0_eq_4},
        {"guard_w0_gt_255", peep_guard_w0_gt_255},
        {"guard_w0_ne_0", peep_guard_w0_ne_0},
        {"guard_w0_w2_low_eq", peep_guard_w0_w2_low_eq},
        {"guard_w1_1_v0_v2", peep_guard_w1_1_v0_v2},
        {"guard_w2_1_v0_v1", peep_guard_w2_1_v0_v1},
        {"guard_l0_eq_l1", peep_guard_l0_eq_l1},
        {"guard_v1_zero_l0_eq_l2", peep_guard_v1_zero_l0_eq_l2},
        {"guard_w0_byte", peep_guard_w0_byte},
    };
    return m;
}
