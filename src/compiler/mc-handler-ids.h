// Generated mapping of host MC rule order to native action/guard handler IDs.
// Keep in sync with the action/guard handler labels in mc-peep.asm.
#pragma once

static const int mc_host_rule_count = 157;

static const int mc_host_action_id[mc_host_rule_count] = {
    -1, -1, -1, -1, -1, -1, -1, -1, 35, 36, 37, 25, 26, 27, 11, 12,
    13, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, 5, 14, -1, -1, -1,
    -1, 15, -1, 32, 28, 29, 33, -1, 7, 8, 9, 22, 23, 24, 16, 17,
    18, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1, -1, 19, 38, 39, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, 20, 34, 21, -1, -1, -1, -1, -1, -1, -1, -1, 10, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, 40, -1, -1, -1, -1, -1, -1, -1, 6, 30,
    31, 41, -1, -1, 4, -1, -1, -1, -1, -1, -1, -1, -1,
};

static const int mc_host_guard_id[mc_host_rule_count] = {
    -1, -1, -1, -1, -1, -1, -1, 1, 16, 16, 16, -1, -1, -1, -1, -1,
    -1, 2, 3, 4, 5, 5, 6, 6, 6, 6, 6, -1, -1, 6, -1, -1,
    -1, -1, -1, 14, 12, 13, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, 1, 1, 1, 7, 8, -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, 17, 18, -1, 17, 18, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1, 9, 9, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, 15, -1, 17, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, 10, 10, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, 17, 18, -1, -1, -1, -1, -1, -1, -1, 11, 12,
    13, 19, 6, 5, 10, -1, -1, -1, -1, -1, -1, -1, -1,
};

static const char *const mc_action_labels[] = {
    "match_fail", "match_fail", "match_fail", "match_fail",
    "action_shorten_byte", "action_add_num", "action_sub_neg",
    "action_poke_byte_const", "action_poke_byte_const", "action_poke_num",
    "action_for_var", "action_neg", "action_ushl", "action_shl8",
    "action_sub", "action_put", "action_and", "action_or", "action_xor",
    "action_comp0", "action_gt_not", "action_lt_not", "action_mul",
    "action_div", "action_mod", "action_iochn_call", "action_iochn_num",
    "action_iochn", "action_main_color_num", "action_main_color",
    "action_print_color_num", "action_main_color", "action_num_poke_dedup",
    "action_peek", "action_str_idx", "action_retarget_jump",
    "action_retarget_cjump", "action_retarget_cnjump", "action_num_cnjump",
    "action_num_cjump", "action_keep", "action_print_char_string",
};

static const char *const mc_guard_labels[] = {
    "guard_fail", "guard_v0_v1", "guard_w0_eq_256", "guard_w0_eq_4",
    "guard_w0_eq_2", "guard_w0_eq_1", "guard_w0_eq_0", "guard_w0_1_v1_v2",
    "guard_w1_1_v0_v2", "guard_w2_1_v0_v1", "guard_w0_byte", "guard_w0_ne_0",
    "guard_b1_print_color", "guard_b0_print_color", "guard_w0_w2_low_eq",
    "guard_w0_gt_255", "guard_can_retarget", "guard_l0_eq_l1",
    "guard_v1_zero_l0_eq_l2", "guard_str0_short_color",
};
