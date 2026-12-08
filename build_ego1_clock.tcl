# ==============================================================================
# EGO1 24-Hour Digital Clock (HH-MM-SS) - Pure XUP_LIB Vivado Block Design Script
# ==============================================================================
# Target Board : EGO1 (Xilinx Artix-7 xc7a35tcsg324-1)
# Vivado Ver.  : Vivado 2019.1 (compatible with 2018.x - 2020.x)
# Logic Library: 100% teacher's XUP_LIB (D:/vivado/Install Vivado/XUP_LIB)
#                + Vivado built-in wiring IPs (xlconstant, xlconcat, xlslice)
# Constraints  : Untouched lab0.xdc
#
# How to run in Vivado Tcl Console:
#   source "D:/我的下載/ego1_clock/build_ego1_clock.tcl"
#
# Controls on EGO1:
#   sys_rst_n (P15 / S6, Active-LOW) : Reset clock to 00-00-00
#   sw0       (R1, rightmost switch) : 0 = Run, 1 = Pause
#   sw7       (P5, leftmost switch)  : 0 = Normal 1 Hz, 1 = Fast 60 Hz Demo
#   btn[3]    (V1 / S3)              : Manual Hour +1 (00..23)
#   btn[2]    (R15 / S2)             : Manual Minute +1 (00..59, no hour carry)
#   btn[0]    (R11 / S0)             : Manual Second Reset to 00
#   ld1_0     (K3)                   : 1 Hz Heartbeat LED
#   ld1_1     (M1)                   : Pause indicator (sw0)
#   ld1_7     (K1)                   : Fast demo mode indicator (sw7)
# ==============================================================================

# --- User Configurable Settings ---
if {![info exists proj_name]} { set proj_name "ego1_clock" }
if {![info exists proj_dir]}  { set proj_dir  "D:/vivado_projects/ego1_clock" }
set part_name      "xc7a35tcsg324-1"
set xup_lib_dir    "D:/vivado/Install Vivado/XUP_LIB"
set script_dir     [file dirname [file normalize [info script]]]
set xdc_src_file   [file join $script_dir "lab0.xdc"]

# Set to 1 to automatically run Synthesis, Implementation, and Bitstream generation.
# Set to 0 to only build the Vivado project and Block Design (for GUI inspection).
if {![info exists run_bitstream]} { set run_bitstream 1 }

# Clock divider ratios (from 100 MHz sys_clk_in). Overridable for fast simulation.
if {![info exists DIV_1HZ]}  { set DIV_1HZ  100000000 } ;# 1 Hz (exact 1 sec)
if {![info exists DIV_60HZ]} { set DIV_60HZ 1666666   } ;# ~60 Hz (1 min / sec demo)
if {![info exists DIV_1KHZ]} { set DIV_1KHZ 100000    } ;# 1 kHz (250 Hz/digit scan)
if {![info exists DIV_50HZ]} { set DIV_50HZ 2000000   } ;# 50 Hz (20 ms debounce)

# ==============================================================================
# Helper Procedures to Build XUP_LIB Cells Cleanly
# ==============================================================================
proc add_xup { parent vlnv name {props {}} } {
    set full_path "${parent}/${name}"
    set cell [create_bd_cell -type ip -vlnv "xilinx.com:xup:${vlnv}:1.0" $full_path]
    if {[llength $props] > 0} {
        set_property -dict $props $cell
    }
    return $cell
}

proc add_const { parent name width val } {
    set cell [create_bd_cell -type ip -vlnv "xilinx.com:ip:xlconstant:1.1" "${parent}/${name}"]
    set_property -dict [list CONFIG.CONST_WIDTH $width CONFIG.CONST_VAL $val] $cell
    return $cell
}

proc add_concat { parent name num_ports } {
    set cell [create_bd_cell -type ip -vlnv "xilinx.com:ip:xlconcat:2.1" "${parent}/${name}"]
    set_property -dict [list CONFIG.NUM_PORTS $num_ports] $cell
    return $cell
}

proc add_slice { parent name din_w bit_hi bit_lo } {
    set dout_w [expr {$bit_hi - $bit_lo + 1}]
    set cell [create_bd_cell -type ip -vlnv "xilinx.com:ip:xlslice:1.0" "${parent}/${name}"]
    set_property -dict [list \
        CONFIG.DIN_WIDTH  $din_w \
        CONFIG.DIN_FROM   $bit_hi \
        CONFIG.DIN_TO     $bit_lo \
        CONFIG.DOUT_WIDTH $dout_w] $cell
    return $cell
}

# ==============================================================================
# Sub-Module Builders (100% XUP_LIB Logic Gates & Flip-Flops)
# ==============================================================================

# --- 1. Synchronous Rising-Edge Detector (2x xup_dff + xup_inv + xup_and2) ---
proc create_edge_det { parent name } {
    set h [create_bd_cell -type hier "${parent}/${name}"]
    set hp [get_property NAME $h]
    set p "${parent}/${name}"

    create_bd_pin -dir I "${p}/clk"
    create_bd_pin -dir I "${p}/sig_in"
    create_bd_pin -dir O "${p}/pulse"

    add_xup $p xup_dff  u_ff1 {CONFIG.DELAY 1}
    add_xup $p xup_dff  u_ff2 {CONFIG.DELAY 1}
    add_xup $p xup_inv  u_inv {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_and {CONFIG.DELAY 0}

    connect_bd_net [get_bd_pins "${p}/clk"]    [get_bd_pins "${p}/u_ff1/clk"] [get_bd_pins "${p}/u_ff2/clk"]
    connect_bd_net [get_bd_pins "${p}/sig_in"] [get_bd_pins "${p}/u_ff1/d"]
    connect_bd_net [get_bd_pins "${p}/u_ff1/q"] [get_bd_pins "${p}/u_ff2/d"] [get_bd_pins "${p}/u_and/a"]
    connect_bd_net [get_bd_pins "${p}/u_ff2/q"] [get_bd_pins "${p}/u_inv/a"]
    connect_bd_net [get_bd_pins "${p}/u_inv/y"] [get_bd_pins "${p}/u_and/b"]
    connect_bd_net [get_bd_pins "${p}/u_and/y"] [get_bd_pins "${p}/pulse"]

    return $h
}

# --- 2. Synchronous Button Debouncer + Single-Cycle Pulse Generator ---
proc create_btn_debouncer { parent name } {
    set h [create_bd_cell -type hier "${parent}/${name}"]
    set p "${parent}/${name}"

    create_bd_pin -dir I "${p}/clk"
    create_bd_pin -dir I "${p}/rst"
    create_bd_pin -dir I "${p}/sample_en"
    create_bd_pin -dir I "${p}/btn_in"
    create_bd_pin -dir O "${p}/btn_pulse"

    add_xup $p xup_dff          u_sync1 {CONFIG.DELAY 1}
    add_xup $p xup_dff          u_sync2 {CONFIG.DELAY 1}
    add_xup $p xup_dff_en_reset u_d0    {CONFIG.DELAY 1}
    add_xup $p xup_dff_en_reset u_d1    {CONFIG.DELAY 1}
    add_xup $p xup_inv          u_inv   {CONFIG.DELAY 0}
    add_xup $p xup_and3         u_and   {CONFIG.DELAY 0}

    connect_bd_net [get_bd_pins "${p}/clk"] \
        [get_bd_pins "${p}/u_sync1/clk"] [get_bd_pins "${p}/u_sync2/clk"] \
        [get_bd_pins "${p}/u_d0/clk"]    [get_bd_pins "${p}/u_d1/clk"]
    connect_bd_net [get_bd_pins "${p}/rst"] \
        [get_bd_pins "${p}/u_d0/reset"]  [get_bd_pins "${p}/u_d1/reset"]
    connect_bd_net [get_bd_pins "${p}/sample_en"] \
        [get_bd_pins "${p}/u_d0/en"]     [get_bd_pins "${p}/u_d1/en"] \
        [get_bd_pins "${p}/u_and/a"]

    connect_bd_net [get_bd_pins "${p}/btn_in"]    [get_bd_pins "${p}/u_sync1/d"]
    connect_bd_net [get_bd_pins "${p}/u_sync1/q"] [get_bd_pins "${p}/u_sync2/d"]
    connect_bd_net [get_bd_pins "${p}/u_sync2/q"] [get_bd_pins "${p}/u_d0/d"]
    connect_bd_net [get_bd_pins "${p}/u_d0/q"]    [get_bd_pins "${p}/u_d1/d"] [get_bd_pins "${p}/u_and/b"]
    connect_bd_net [get_bd_pins "${p}/u_d1/q"]    [get_bd_pins "${p}/u_inv/a"]
    connect_bd_net [get_bd_pins "${p}/u_inv/y"]   [get_bd_pins "${p}/u_and/c"]
    connect_bd_net [get_bd_pins "${p}/u_and/y"]   [get_bd_pins "${p}/btn_pulse"]

    return $h
}

# --- 3. Synchronous Mod-10 BCD Counter (0..9, self-correcting) ---
proc create_bcd_mod10 { parent name } {
    set h [create_bd_cell -type hier "${parent}/${name}"]
    set p "${parent}/${name}"

    create_bd_pin -dir I "${p}/clk"
    create_bd_pin -dir I "${p}/rst"
    create_bd_pin -dir I "${p}/en"
    create_bd_pin -dir O -from 3 -to 0 "${p}/q"
    create_bd_pin -dir O "${p}/tc"

    # 4 D-Flip-Flops
    for {set i 0} {$i < 4} {incr i} {
        add_xup $p xup_dff_en_reset "u_q${i}" {CONFIG.DELAY 1}
        connect_bd_net [get_bd_pins "${p}/clk"] [get_bd_pins "${p}/u_q${i}/clk"]
        connect_bd_net [get_bd_pins "${p}/rst"] [get_bd_pins "${p}/u_q${i}/reset"]
        connect_bd_net [get_bd_pins "${p}/en"]  [get_bd_pins "${p}/u_q${i}/en"]
    }

    # Binary incrementer: Q + 1
    add_xup $p xup_inv  u_inc0 {CONFIG.DELAY 0}
    add_xup $p xup_xor2 u_inc1 {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_c1   {CONFIG.DELAY 0}
    add_xup $p xup_xor2 u_inc2 {CONFIG.DELAY 0}
    add_xup $p xup_and3 u_c2   {CONFIG.DELAY 0}
    add_xup $p xup_xor2 u_inc3 {CONFIG.DELAY 0}

    connect_bd_net [get_bd_pins "${p}/u_q0/q"] \
        [get_bd_pins "${p}/u_inc0/a"] [get_bd_pins "${p}/u_inc1/b"] \
        [get_bd_pins "${p}/u_c1/b"]   [get_bd_pins "${p}/u_c2/c"]
    connect_bd_net [get_bd_pins "${p}/u_q1/q"] \
        [get_bd_pins "${p}/u_inc1/a"] [get_bd_pins "${p}/u_c1/a"] [get_bd_pins "${p}/u_c2/b"]
    connect_bd_net [get_bd_pins "${p}/u_c1/y"]   [get_bd_pins "${p}/u_inc2/b"]
    connect_bd_net [get_bd_pins "${p}/u_q2/q"] \
        [get_bd_pins "${p}/u_inc2/a"] [get_bd_pins "${p}/u_c2/a"]
    connect_bd_net [get_bd_pins "${p}/u_c2/y"]   [get_bd_pins "${p}/u_inc3/b"]
    connect_bd_net [get_bd_pins "${p}/u_q3/q"]   [get_bd_pins "${p}/u_inc3/a"]

    # Wrap when Q >= 9: wrap = q3 & (q2 | q1 | q0)
    add_xup $p xup_or3  u_or_low {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_wrap   {CONFIG.DELAY 0}
    add_xup $p xup_inv  u_nwrap  {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_tc     {CONFIG.DELAY 0}

    connect_bd_net [get_bd_pins "${p}/u_q2/q"]     [get_bd_pins "${p}/u_or_low/a"]
    connect_bd_net [get_bd_pins "${p}/u_q1/q"]     [get_bd_pins "${p}/u_or_low/b"]
    connect_bd_net [get_bd_pins "${p}/u_q0/q"]     [get_bd_pins "${p}/u_or_low/c"]
    connect_bd_net [get_bd_pins "${p}/u_q3/q"]     [get_bd_pins "${p}/u_wrap/a"]
    connect_bd_net [get_bd_pins "${p}/u_or_low/y"] [get_bd_pins "${p}/u_wrap/b"]
    connect_bd_net [get_bd_pins "${p}/u_wrap/y"]   [get_bd_pins "${p}/u_nwrap/a"] [get_bd_pins "${p}/u_tc/b"]
    connect_bd_net [get_bd_pins "${p}/en"]         [get_bd_pins "${p}/u_tc/a"]
    connect_bd_net [get_bd_pins "${p}/u_tc/y"]     [get_bd_pins "${p}/tc"]

    # Next state D_i = inc_i & ~wrap
    for {set i 0} {$i < 4} {incr i} {
        add_xup $p xup_and2 "u_d${i}" {CONFIG.DELAY 0}
        connect_bd_net [get_bd_pins "${p}/u_inc${i}/y"] [get_bd_pins "${p}/u_d${i}/a"]
        connect_bd_net [get_bd_pins "${p}/u_nwrap/y"]   [get_bd_pins "${p}/u_d${i}/b"]
        connect_bd_net [get_bd_pins "${p}/u_d${i}/y"]   [get_bd_pins "${p}/u_q${i}/d"]
    }

    # Concatenate Q[3:0]
    add_concat $p u_cat 4
    connect_bd_net [get_bd_pins "${p}/u_q0/q"] [get_bd_pins "${p}/u_cat/In0"]
    connect_bd_net [get_bd_pins "${p}/u_q1/q"] [get_bd_pins "${p}/u_cat/In1"]
    connect_bd_net [get_bd_pins "${p}/u_q2/q"] [get_bd_pins "${p}/u_cat/In2"]
    connect_bd_net [get_bd_pins "${p}/u_q3/q"] [get_bd_pins "${p}/u_cat/In3"]
    connect_bd_net [get_bd_pins "${p}/u_cat/dout"] [get_bd_pins "${p}/q"]

    return $h
}

# --- 4. Synchronous Mod-6 BCD Counter (0..5, self-correcting) ---
proc create_bcd_mod6 { parent name } {
    set h [create_bd_cell -type hier "${parent}/${name}"]
    set p "${parent}/${name}"

    create_bd_pin -dir I "${p}/clk"
    create_bd_pin -dir I "${p}/rst"
    create_bd_pin -dir I "${p}/en"
    create_bd_pin -dir O -from 3 -to 0 "${p}/q"
    create_bd_pin -dir O "${p}/tc"

    # 3 D-Flip-Flops (q3 tied to 0)
    for {set i 0} {$i < 3} {incr i} {
        add_xup $p xup_dff_en_reset "u_q${i}" {CONFIG.DELAY 1}
        connect_bd_net [get_bd_pins "${p}/clk"] [get_bd_pins "${p}/u_q${i}/clk"]
        connect_bd_net [get_bd_pins "${p}/rst"] [get_bd_pins "${p}/u_q${i}/reset"]
        connect_bd_net [get_bd_pins "${p}/en"]  [get_bd_pins "${p}/u_q${i}/en"]
    }

    add_xup $p xup_inv  u_inc0 {CONFIG.DELAY 0}
    add_xup $p xup_xor2 u_inc1 {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_c1   {CONFIG.DELAY 0}
    add_xup $p xup_xor2 u_inc2 {CONFIG.DELAY 0}

    connect_bd_net [get_bd_pins "${p}/u_q0/q"] \
        [get_bd_pins "${p}/u_inc0/a"] [get_bd_pins "${p}/u_inc1/b"] [get_bd_pins "${p}/u_c1/b"]
    connect_bd_net [get_bd_pins "${p}/u_q1/q"] \
        [get_bd_pins "${p}/u_inc1/a"] [get_bd_pins "${p}/u_c1/a"]
    connect_bd_net [get_bd_pins "${p}/u_c1/y"] [get_bd_pins "${p}/u_inc2/b"]
    connect_bd_net [get_bd_pins "${p}/u_q2/q"] [get_bd_pins "${p}/u_inc2/a"]

    # Wrap when Q >= 5: wrap = q2 & (q1 | q0)
    add_xup $p xup_or2  u_or_low {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_wrap   {CONFIG.DELAY 0}
    add_xup $p xup_inv  u_nwrap  {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_tc     {CONFIG.DELAY 0}

    connect_bd_net [get_bd_pins "${p}/u_q1/q"]     [get_bd_pins "${p}/u_or_low/a"]
    connect_bd_net [get_bd_pins "${p}/u_q0/q"]     [get_bd_pins "${p}/u_or_low/b"]
    connect_bd_net [get_bd_pins "${p}/u_q2/q"]     [get_bd_pins "${p}/u_wrap/a"]
    connect_bd_net [get_bd_pins "${p}/u_or_low/y"] [get_bd_pins "${p}/u_wrap/b"]
    connect_bd_net [get_bd_pins "${p}/u_wrap/y"]   [get_bd_pins "${p}/u_nwrap/a"] [get_bd_pins "${p}/u_tc/b"]
    connect_bd_net [get_bd_pins "${p}/en"]         [get_bd_pins "${p}/u_tc/a"]
    connect_bd_net [get_bd_pins "${p}/u_tc/y"]     [get_bd_pins "${p}/tc"]

    for {set i 0} {$i < 3} {incr i} {
        add_xup $p xup_and2 "u_d${i}" {CONFIG.DELAY 0}
        connect_bd_net [get_bd_pins "${p}/u_inc${i}/y"] [get_bd_pins "${p}/u_d${i}/a"]
        connect_bd_net [get_bd_pins "${p}/u_nwrap/y"]   [get_bd_pins "${p}/u_d${i}/b"]
        connect_bd_net [get_bd_pins "${p}/u_d${i}/y"]   [get_bd_pins "${p}/u_q${i}/d"]
    }

    add_const  $p u_zero 1 0
    add_concat $p u_cat  4
    connect_bd_net [get_bd_pins "${p}/u_q0/q"]      [get_bd_pins "${p}/u_cat/In0"]
    connect_bd_net [get_bd_pins "${p}/u_q1/q"]      [get_bd_pins "${p}/u_cat/In1"]
    connect_bd_net [get_bd_pins "${p}/u_q2/q"]      [get_bd_pins "${p}/u_cat/In2"]
    connect_bd_net [get_bd_pins "${p}/u_zero/dout"] [get_bd_pins "${p}/u_cat/In3"]
    connect_bd_net [get_bd_pins "${p}/u_cat/dout"]  [get_bd_pins "${p}/q"]

    return $h
}

# --- 5. Synchronous 24-Hour BCD Counter (00..23) ---
proc create_hour_mod24 { parent name } {
    set h [create_bd_cell -type hier "${parent}/${name}"]
    set p "${parent}/${name}"

    create_bd_pin -dir I "${p}/clk"
    create_bd_pin -dir I "${p}/rst"
    create_bd_pin -dir I "${p}/en"
    create_bd_pin -dir O -from 3 -to 0 "${p}/h0"
    create_bd_pin -dir O -from 3 -to 0 "${p}/h1"

    # Hour ones (Mod-10)
    create_bcd_mod10 $p u_h0

    # Hour tens (2-bit counter 0..2, reset on wrap_24)
    add_xup $p xup_dff_en_reset u_h1_q0 {CONFIG.DELAY 1}
    add_xup $p xup_dff_en_reset u_h1_q1 {CONFIG.DELAY 1}
    add_xup $p xup_inv          u_h1_d0 {CONFIG.DELAY 0}
    add_xup $p xup_xor2         u_h1_d1 {CONFIG.DELAY 0}

    connect_bd_net [get_bd_pins "${p}/clk"] \
        [get_bd_pins "${p}/u_h0/clk"] [get_bd_pins "${p}/u_h1_q0/clk"] [get_bd_pins "${p}/u_h1_q1/clk"]
    connect_bd_net [get_bd_pins "${p}/en"] [get_bd_pins "${p}/u_h0/en"]
    connect_bd_net [get_bd_pins "${p}/u_h0/tc"] [get_bd_pins "${p}/u_h1_q0/en"] [get_bd_pins "${p}/u_h1_q1/en"]

    connect_bd_net [get_bd_pins "${p}/u_h1_q0/q"] [get_bd_pins "${p}/u_h1_d0/a"] [get_bd_pins "${p}/u_h1_d1/b"]
    connect_bd_net [get_bd_pins "${p}/u_h1_q1/q"] [get_bd_pins "${p}/u_h1_d1/a"]
    connect_bd_net [get_bd_pins "${p}/u_h1_d0/y"] [get_bd_pins "${p}/u_h1_q0/d"]
    connect_bd_net [get_bd_pins "${p}/u_h1_d1/y"] [get_bd_pins "${p}/u_h1_q1/d"]

    # Detect hour >= 23: wrap_24 = (h1_1 & h1_0) | (h1_1 & (h0_3 | h0_2 | (h0_1 & h0_0)))
    add_slice $p u_s0 4 0 0
    add_slice $p u_s1 4 1 1
    add_slice $p u_s2 4 2 2
    add_slice $p u_s3 4 3 3

    connect_bd_net [get_bd_pins "${p}/u_h0/q"] \
        [get_bd_pins "${p}/h0"] \
        [get_bd_pins "${p}/u_s0/Din"] [get_bd_pins "${p}/u_s1/Din"] \
        [get_bd_pins "${p}/u_s2/Din"] [get_bd_pins "${p}/u_s3/Din"]

    add_xup $p xup_and2 u_h0_10   {CONFIG.DELAY 0}
    add_xup $p xup_or3  u_h0_ge3  {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_is23    {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_is3x    {CONFIG.DELAY 0}
    add_xup $p xup_or2  u_wrap24  {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_en_wrap {CONFIG.DELAY 0}
    add_xup $p xup_or2  u_rst_h   {CONFIG.DELAY 0}

    connect_bd_net [get_bd_pins "${p}/u_s1/Dout"] [get_bd_pins "${p}/u_h0_10/a"]
    connect_bd_net [get_bd_pins "${p}/u_s0/Dout"] [get_bd_pins "${p}/u_h0_10/b"]
    connect_bd_net [get_bd_pins "${p}/u_s3/Dout"] [get_bd_pins "${p}/u_h0_ge3/a"]
    connect_bd_net [get_bd_pins "${p}/u_s2/Dout"] [get_bd_pins "${p}/u_h0_ge3/b"]
    connect_bd_net [get_bd_pins "${p}/u_h0_10/y"] [get_bd_pins "${p}/u_h0_ge3/c"]

    connect_bd_net [get_bd_pins "${p}/u_h1_q1/q"]  [get_bd_pins "${p}/u_is23/a"] [get_bd_pins "${p}/u_is3x/a"]
    connect_bd_net [get_bd_pins "${p}/u_h0_ge3/y"] [get_bd_pins "${p}/u_is23/b"]
    connect_bd_net [get_bd_pins "${p}/u_h1_q0/q"]  [get_bd_pins "${p}/u_is3x/b"]
    connect_bd_net [get_bd_pins "${p}/u_is23/y"]   [get_bd_pins "${p}/u_wrap24/a"]
    connect_bd_net [get_bd_pins "${p}/u_is3x/y"]   [get_bd_pins "${p}/u_wrap24/b"]

    connect_bd_net [get_bd_pins "${p}/en"]         [get_bd_pins "${p}/u_en_wrap/a"]
    connect_bd_net [get_bd_pins "${p}/u_wrap24/y"] [get_bd_pins "${p}/u_en_wrap/b"]
    connect_bd_net [get_bd_pins "${p}/rst"]        [get_bd_pins "${p}/u_rst_h/a"]
    connect_bd_net [get_bd_pins "${p}/u_en_wrap/y"] [get_bd_pins "${p}/u_rst_h/b"]

    connect_bd_net [get_bd_pins "${p}/u_rst_h/y"] \
        [get_bd_pins "${p}/u_h0/rst"] [get_bd_pins "${p}/u_h1_q0/reset"] [get_bd_pins "${p}/u_h1_q1/reset"]

    # Output H1[3:0]
    add_const  $p u_zero2 2 0
    add_concat $p u_cat_h1 3
    connect_bd_net [get_bd_pins "${p}/u_h1_q0/q"]    [get_bd_pins "${p}/u_cat_h1/In0"]
    connect_bd_net [get_bd_pins "${p}/u_h1_q1/q"]    [get_bd_pins "${p}/u_cat_h1/In1"]
    connect_bd_net [get_bd_pins "${p}/u_zero2/dout"] [get_bd_pins "${p}/u_cat_h1/In2"]
    connect_bd_net [get_bd_pins "${p}/u_cat_h1/dout"] [get_bd_pins "${p}/h1"]

    return $h
}

# --- 6. Pure Gate-Level BCD-to-7-Segment Decoder (Active-HIGH Common Cathode) ---
# seg[7:0] = {dp, g, f, e, d, c, b, a} matching lab0.xdc segment1[7:0] & segment2[7:0]
proc create_bcd_to_7seg { parent name } {
    set h [create_bd_cell -type hier "${parent}/${name}"]
    set p "${parent}/${name}"

    create_bd_pin -dir I -from 3 -to 0 "${p}/bcd"
    create_bd_pin -dir O -from 7 -to 0 "${p}/seg"

    # Slice BCD bits d0..d3
    add_slice $p u_d0 4 0 0
    add_slice $p u_d1 4 1 1
    add_slice $p u_d2 4 2 2
    add_slice $p u_d3 4 3 3
    connect_bd_net [get_bd_pins "${p}/bcd"] \
        [get_bd_pins "${p}/u_d0/Din"] [get_bd_pins "${p}/u_d1/Din"] \
        [get_bd_pins "${p}/u_d2/Din"] [get_bd_pins "${p}/u_d3/Din"]

    # Inverters for ~d0, ~d1, ~d2
    add_xup $p xup_inv u_nd0 {CONFIG.DELAY 0}
    add_xup $p xup_inv u_nd1 {CONFIG.DELAY 0}
    add_xup $p xup_inv u_nd2 {CONFIG.DELAY 0}
    connect_bd_net [get_bd_pins "${p}/u_d0/Dout"] [get_bd_pins "${p}/u_nd0/a"]
    connect_bd_net [get_bd_pins "${p}/u_d1/Dout"] [get_bd_pins "${p}/u_nd1/a"]
    connect_bd_net [get_bd_pins "${p}/u_d2/Dout"] [get_bd_pins "${p}/u_nd2/a"]

    # Shared product terms
    add_xup $p xup_and2 u_nd2_nd0    {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_d2_d0      {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_nd1_nd0    {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_d1_d0      {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_nd2_d1     {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_d1_nd0     {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_d2_nd1     {CONFIG.DELAY 0}
    add_xup $p xup_and2 u_d2_nd0     {CONFIG.DELAY 0}
    add_xup $p xup_and3 u_d2_nd1_d0  {CONFIG.DELAY 0}

    connect_bd_net [get_bd_pins "${p}/u_nd2/y"]   [get_bd_pins "${p}/u_nd2_nd0/a"] [get_bd_pins "${p}/u_nd2_d1/a"]
    connect_bd_net [get_bd_pins "${p}/u_nd0/y"]   [get_bd_pins "${p}/u_nd2_nd0/b"] [get_bd_pins "${p}/u_nd1_nd0/b"] \
                                                   [get_bd_pins "${p}/u_d1_nd0/b"]  [get_bd_pins "${p}/u_d2_nd0/b"]
    connect_bd_net [get_bd_pins "${p}/u_d2/Dout"] [get_bd_pins "${p}/u_d2_d0/a"]    [get_bd_pins "${p}/u_d2_nd1/a"] \
                                                   [get_bd_pins "${p}/u_d2_nd0/a"]  [get_bd_pins "${p}/u_d2_nd1_d0/a"]
    connect_bd_net [get_bd_pins "${p}/u_d0/Dout"] [get_bd_pins "${p}/u_d2_d0/b"]    [get_bd_pins "${p}/u_d1_d0/b"] \
                                                   [get_bd_pins "${p}/u_d2_nd1_d0/c"]
    connect_bd_net [get_bd_pins "${p}/u_nd1/y"]   [get_bd_pins "${p}/u_nd1_nd0/a"]  [get_bd_pins "${p}/u_d2_nd1/b"] \
                                                   [get_bd_pins "${p}/u_d2_nd1_d0/b"]
    connect_bd_net [get_bd_pins "${p}/u_d1/Dout"] [get_bd_pins "${p}/u_d1_d0/a"]    [get_bd_pins "${p}/u_nd2_d1/b"] \
                                                   [get_bd_pins "${p}/u_d1_nd0/a"]

    # Segment a = d3 | d1 | (d2 & d0) | (~d2 & ~d0)
    add_xup $p xup_or4 u_seg_a {CONFIG.DELAY 0}
    connect_bd_net [get_bd_pins "${p}/u_d3/Dout"]    [get_bd_pins "${p}/u_seg_a/a"]
    connect_bd_net [get_bd_pins "${p}/u_d1/Dout"]    [get_bd_pins "${p}/u_seg_a/b"]
    connect_bd_net [get_bd_pins "${p}/u_d2_d0/y"]    [get_bd_pins "${p}/u_seg_a/c"]
    connect_bd_net [get_bd_pins "${p}/u_nd2_nd0/y"]  [get_bd_pins "${p}/u_seg_a/d"]

    # Segment b = ~d2 | (~d1 & ~d0) | (d1 & d0)
    add_xup $p xup_or3 u_seg_b {CONFIG.DELAY 0}
    connect_bd_net [get_bd_pins "${p}/u_nd2/y"]      [get_bd_pins "${p}/u_seg_b/a"]
    connect_bd_net [get_bd_pins "${p}/u_nd1_nd0/y"]  [get_bd_pins "${p}/u_seg_b/b"]
    connect_bd_net [get_bd_pins "${p}/u_d1_d0/y"]    [get_bd_pins "${p}/u_seg_b/c"]

    # Segment c = d2 | ~d1 | d0
    add_xup $p xup_or3 u_seg_c {CONFIG.DELAY 0}
    connect_bd_net [get_bd_pins "${p}/u_d2/Dout"]    [get_bd_pins "${p}/u_seg_c/a"]
    connect_bd_net [get_bd_pins "${p}/u_nd1/y"]      [get_bd_pins "${p}/u_seg_c/b"]
    connect_bd_net [get_bd_pins "${p}/u_d0/Dout"]    [get_bd_pins "${p}/u_seg_c/c"]

    # Segment d = d3 | (~d2 & ~d0) | (~d2 & d1) | (d1 & ~d0) | (d2 & ~d1 & d0)
    add_xup $p xup_or5 u_seg_d {CONFIG.DELAY 0}
    connect_bd_net [get_bd_pins "${p}/u_d3/Dout"]     [get_bd_pins "${p}/u_seg_d/a"]
    connect_bd_net [get_bd_pins "${p}/u_nd2_nd0/y"]   [get_bd_pins "${p}/u_seg_d/b"]
    connect_bd_net [get_bd_pins "${p}/u_nd2_d1/y"]    [get_bd_pins "${p}/u_seg_d/c"]
    connect_bd_net [get_bd_pins "${p}/u_d1_nd0/y"]    [get_bd_pins "${p}/u_seg_d/d"]
    connect_bd_net [get_bd_pins "${p}/u_d2_nd1_d0/y"] [get_bd_pins "${p}/u_seg_d/e"]

    # Segment e = (~d2 & ~d0) | (d1 & ~d0)
    add_xup $p xup_or2 u_seg_e {CONFIG.DELAY 0}
    connect_bd_net [get_bd_pins "${p}/u_nd2_nd0/y"]  [get_bd_pins "${p}/u_seg_e/a"]
    connect_bd_net [get_bd_pins "${p}/u_d1_nd0/y"]   [get_bd_pins "${p}/u_seg_e/b"]

    # Segment f = d3 | (~d1 & ~d0) | (d2 & ~d1) | (d2 & ~d0)
    add_xup $p xup_or4 u_seg_f {CONFIG.DELAY 0}
    connect_bd_net [get_bd_pins "${p}/u_d3/Dout"]    [get_bd_pins "${p}/u_seg_f/a"]
    connect_bd_net [get_bd_pins "${p}/u_nd1_nd0/y"]  [get_bd_pins "${p}/u_seg_f/b"]
    connect_bd_net [get_bd_pins "${p}/u_d2_nd1/y"]   [get_bd_pins "${p}/u_seg_f/c"]
    connect_bd_net [get_bd_pins "${p}/u_d2_nd0/y"]   [get_bd_pins "${p}/u_seg_f/d"]

    # Segment g = d3 | (d2 & ~d1) | (~d2 & d1) | (d1 & ~d0)
    add_xup $p xup_or4 u_seg_g {CONFIG.DELAY 0}
    connect_bd_net [get_bd_pins "${p}/u_d3/Dout"]    [get_bd_pins "${p}/u_seg_g/a"]
    connect_bd_net [get_bd_pins "${p}/u_d2_nd1/y"]   [get_bd_pins "${p}/u_seg_g/b"]
    connect_bd_net [get_bd_pins "${p}/u_nd2_d1/y"]   [get_bd_pins "${p}/u_seg_g/c"]
    connect_bd_net [get_bd_pins "${p}/u_d1_nd0/y"]   [get_bd_pins "${p}/u_seg_g/d"]

    # Decimal point dp = 0
    add_const $p u_dp 1 0

    # Pack seg[7:0] = {dp, g, f, e, d, c, b, a}
    add_concat $p u_cat 8
    connect_bd_net [get_bd_pins "${p}/u_seg_a/y"] [get_bd_pins "${p}/u_cat/In0"]
    connect_bd_net [get_bd_pins "${p}/u_seg_b/y"] [get_bd_pins "${p}/u_cat/In1"]
    connect_bd_net [get_bd_pins "${p}/u_seg_c/y"] [get_bd_pins "${p}/u_cat/In2"]
    connect_bd_net [get_bd_pins "${p}/u_seg_d/y"] [get_bd_pins "${p}/u_cat/In3"]
    connect_bd_net [get_bd_pins "${p}/u_seg_e/y"] [get_bd_pins "${p}/u_cat/In4"]
    connect_bd_net [get_bd_pins "${p}/u_seg_f/y"] [get_bd_pins "${p}/u_cat/In5"]
    connect_bd_net [get_bd_pins "${p}/u_seg_g/y"] [get_bd_pins "${p}/u_cat/In6"]
    connect_bd_net [get_bd_pins "${p}/u_dp/dout"] [get_bd_pins "${p}/u_cat/In7"]
    connect_bd_net [get_bd_pins "${p}/u_cat/dout"] [get_bd_pins "${p}/seg"]

    return $h
}

# ==============================================================================
# Step 1: Create Vivado Project & Register Teacher's XUP_LIB IP Repository
# ==============================================================================
puts "INFO: Creating Vivado project '$proj_name' in '$proj_dir'..."
if {[llength [get_projects -quiet]] > 0} {
    close_project
}
create_project $proj_name $proj_dir -part $part_name -force

set_property ip_repo_paths [list $xup_lib_dir] [current_project]
update_ip_catalog -rebuild

# ==============================================================================
# Step 2: Create Top-Level Block Design & External Ports (Matching lab0.xdc)
# ==============================================================================
create_bd_design $proj_name

create_bd_port -dir I sys_clk_in
create_bd_port -dir I sys_rst_n
create_bd_port -dir I sw0
create_bd_port -dir I sw7
create_bd_port -dir I -from 4 -to 0 btn

create_bd_port -dir O seg0
create_bd_port -dir O seg1
create_bd_port -dir O seg2
create_bd_port -dir O seg3
create_bd_port -dir O seg4
create_bd_port -dir O seg5
create_bd_port -dir O seg6
create_bd_port -dir O seg7

create_bd_port -dir O -from 7 -to 0 segment1
create_bd_port -dir O -from 7 -to 0 segment2

create_bd_port -dir O ld1_0
create_bd_port -dir O ld1_1
create_bd_port -dir O ld1_7

# ==============================================================================
# Step 3: Hierarchy 1 - clk_and_ctrl (Clock Dividers, Mode Select, Debouncers)
# ==============================================================================
set h_ctrl [create_bd_cell -type hier "/clk_and_ctrl"]
set p_ctrl "/clk_and_ctrl"

create_bd_pin -dir I "${p_ctrl}/sys_clk_in"
create_bd_pin -dir I "${p_ctrl}/sys_rst_n"
create_bd_pin -dir I "${p_ctrl}/sw0"
create_bd_pin -dir I "${p_ctrl}/sw7"
create_bd_pin -dir I -from 4 -to 0 "${p_ctrl}/btn"

create_bd_pin -dir O "${p_ctrl}/rst"
create_bd_pin -dir O "${p_ctrl}/en_sec"
create_bd_pin -dir O "${p_ctrl}/tick_1khz"
create_bd_pin -dir O "${p_ctrl}/clk_1hz_led"
create_bd_pin -dir O "${p_ctrl}/btn_hr_pulse"
create_bd_pin -dir O "${p_ctrl}/btn_min_pulse"
create_bd_pin -dir O "${p_ctrl}/btn_sec_clr_pulse"

# Active-HIGH reset: rst = ~sys_rst_n
add_xup $p_ctrl xup_inv u_rst_inv {CONFIG.DELAY 0}
connect_bd_net [get_bd_pins "${p_ctrl}/sys_rst_n"] [get_bd_pins "${p_ctrl}/u_rst_inv/a"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_rst_inv/y"] [get_bd_pins "${p_ctrl}/rst"]

# 4x xup_clk_divider
add_xup $p_ctrl xup_clk_divider u_div_1hz  [list CONFIG.SIZE $DIV_1HZ]
add_xup $p_ctrl xup_clk_divider u_div_60hz [list CONFIG.SIZE $DIV_60HZ]
add_xup $p_ctrl xup_clk_divider u_div_1khz [list CONFIG.SIZE $DIV_1KHZ]
add_xup $p_ctrl xup_clk_divider u_div_50hz [list CONFIG.SIZE $DIV_50HZ]

connect_bd_net [get_bd_pins "${p_ctrl}/sys_clk_in"] \
    [get_bd_pins "${p_ctrl}/u_div_1hz/clkin"]  [get_bd_pins "${p_ctrl}/u_div_60hz/clkin"] \
    [get_bd_pins "${p_ctrl}/u_div_1khz/clkin"] [get_bd_pins "${p_ctrl}/u_div_50hz/clkin"]

# 4x Rising-edge detectors (convert slow square waves to 1-cycle 100MHz pulses)
create_edge_det $p_ctrl u_edge_1hz
create_edge_det $p_ctrl u_edge_60hz
create_edge_det $p_ctrl u_edge_1khz
create_edge_det $p_ctrl u_edge_50hz

connect_bd_net [get_bd_pins "${p_ctrl}/sys_clk_in"] \
    [get_bd_pins "${p_ctrl}/u_edge_1hz/clk"]  [get_bd_pins "${p_ctrl}/u_edge_60hz/clk"] \
    [get_bd_pins "${p_ctrl}/u_edge_1khz/clk"] [get_bd_pins "${p_ctrl}/u_edge_50hz/clk"]

connect_bd_net [get_bd_pins "${p_ctrl}/u_div_1hz/clkout"]  [get_bd_pins "${p_ctrl}/u_edge_1hz/sig_in"] [get_bd_pins "${p_ctrl}/clk_1hz_led"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_div_60hz/clkout"] [get_bd_pins "${p_ctrl}/u_edge_60hz/sig_in"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_div_1khz/clkout"] [get_bd_pins "${p_ctrl}/u_edge_1khz/sig_in"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_div_50hz/clkout"] [get_bd_pins "${p_ctrl}/u_edge_50hz/sig_in"]

connect_bd_net [get_bd_pins "${p_ctrl}/u_edge_1khz/pulse"] [get_bd_pins "${p_ctrl}/tick_1khz"]

# Speed select (sw7: 0=1Hz, 1=60Hz) and Pause gate (sw0: 0=Run, 1=Pause)
add_xup $p_ctrl xup_2_to_1_mux u_speed_mux {CONFIG.DELAY 0}
add_xup $p_ctrl xup_inv        u_run_inv   {CONFIG.DELAY 0}
add_xup $p_ctrl xup_and2       u_en_sec    {CONFIG.DELAY 0}

connect_bd_net [get_bd_pins "${p_ctrl}/u_edge_1hz/pulse"]  [get_bd_pins "${p_ctrl}/u_speed_mux/a"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_edge_60hz/pulse"] [get_bd_pins "${p_ctrl}/u_speed_mux/b"]
connect_bd_net [get_bd_pins "${p_ctrl}/sw7"]               [get_bd_pins "${p_ctrl}/u_speed_mux/select"]
connect_bd_net [get_bd_pins "${p_ctrl}/sw0"]               [get_bd_pins "${p_ctrl}/u_run_inv/a"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_speed_mux/y"]     [get_bd_pins "${p_ctrl}/u_en_sec/a"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_run_inv/y"]       [get_bd_pins "${p_ctrl}/u_en_sec/b"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_en_sec/y"]        [get_bd_pins "${p_ctrl}/en_sec"]

# Slice btn[3] (Hour+), btn[2] (Min+), btn[0] (Sec Clear) & Debounce
add_slice $p_ctrl u_btn3_sl 5 3 3
add_slice $p_ctrl u_btn2_sl 5 2 2
add_slice $p_ctrl u_btn0_sl 5 0 0

connect_bd_net [get_bd_pins "${p_ctrl}/btn"] \
    [get_bd_pins "${p_ctrl}/u_btn3_sl/Din"] [get_bd_pins "${p_ctrl}/u_btn2_sl/Din"] [get_bd_pins "${p_ctrl}/u_btn0_sl/Din"]

create_btn_debouncer $p_ctrl u_deb_hr
create_btn_debouncer $p_ctrl u_deb_min
create_btn_debouncer $p_ctrl u_deb_sec_clr

connect_bd_net [get_bd_pins "${p_ctrl}/sys_clk_in"] \
    [get_bd_pins "${p_ctrl}/u_deb_hr/clk"] [get_bd_pins "${p_ctrl}/u_deb_min/clk"] [get_bd_pins "${p_ctrl}/u_deb_sec_clr/clk"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_rst_inv/y"] \
    [get_bd_pins "${p_ctrl}/u_deb_hr/rst"] [get_bd_pins "${p_ctrl}/u_deb_min/rst"] [get_bd_pins "${p_ctrl}/u_deb_sec_clr/rst"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_edge_50hz/pulse"] \
    [get_bd_pins "${p_ctrl}/u_deb_hr/sample_en"] [get_bd_pins "${p_ctrl}/u_deb_min/sample_en"] [get_bd_pins "${p_ctrl}/u_deb_sec_clr/sample_en"]

connect_bd_net [get_bd_pins "${p_ctrl}/u_btn3_sl/Dout"] [get_bd_pins "${p_ctrl}/u_deb_hr/btn_in"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_btn2_sl/Dout"] [get_bd_pins "${p_ctrl}/u_deb_min/btn_in"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_btn0_sl/Dout"] [get_bd_pins "${p_ctrl}/u_deb_sec_clr/btn_in"]

connect_bd_net [get_bd_pins "${p_ctrl}/u_deb_hr/btn_pulse"]      [get_bd_pins "${p_ctrl}/btn_hr_pulse"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_deb_min/btn_pulse"]     [get_bd_pins "${p_ctrl}/btn_min_pulse"]
connect_bd_net [get_bd_pins "${p_ctrl}/u_deb_sec_clr/btn_pulse"] [get_bd_pins "${p_ctrl}/btn_sec_clr_pulse"]

# ==============================================================================
# Step 4: Hierarchy 2 - time_counter (HH:MM:SS Synchronous BCD Counters)
# ==============================================================================
set h_cnt [create_bd_cell -type hier "/time_counter"]
set p_cnt "/time_counter"

create_bd_pin -dir I "${p_cnt}/clk"
create_bd_pin -dir I "${p_cnt}/rst"
create_bd_pin -dir I "${p_cnt}/en_sec"
create_bd_pin -dir I "${p_cnt}/btn_hr_pulse"
create_bd_pin -dir I "${p_cnt}/btn_min_pulse"
create_bd_pin -dir I "${p_cnt}/btn_sec_clr_pulse"

create_bd_pin -dir O -from 3 -to 0 "${p_cnt}/s0"
create_bd_pin -dir O -from 3 -to 0 "${p_cnt}/s1"
create_bd_pin -dir O -from 3 -to 0 "${p_cnt}/m0"
create_bd_pin -dir O -from 3 -to 0 "${p_cnt}/m1"
create_bd_pin -dir O -from 3 -to 0 "${p_cnt}/h0"
create_bd_pin -dir O -from 3 -to 0 "${p_cnt}/h1"

# Seconds (00..59), reset by global rst OR btn_sec_clr_pulse
add_xup $p_cnt xup_or2 u_rst_sec {CONFIG.DELAY 0}
connect_bd_net [get_bd_pins "${p_cnt}/rst"]               [get_bd_pins "${p_cnt}/u_rst_sec/a"]
connect_bd_net [get_bd_pins "${p_cnt}/btn_sec_clr_pulse"] [get_bd_pins "${p_cnt}/u_rst_sec/b"]

create_bcd_mod10 $p_cnt u_sec_ones
create_bcd_mod6  $p_cnt u_sec_tens

connect_bd_net [get_bd_pins "${p_cnt}/clk"] [get_bd_pins "${p_cnt}/u_sec_ones/clk"] [get_bd_pins "${p_cnt}/u_sec_tens/clk"]
connect_bd_net [get_bd_pins "${p_cnt}/u_rst_sec/y"] [get_bd_pins "${p_cnt}/u_sec_ones/rst"] [get_bd_pins "${p_cnt}/u_sec_tens/rst"]
connect_bd_net [get_bd_pins "${p_cnt}/en_sec"]        [get_bd_pins "${p_cnt}/u_sec_ones/en"]
connect_bd_net [get_bd_pins "${p_cnt}/u_sec_ones/tc"] [get_bd_pins "${p_cnt}/u_sec_tens/en"]
connect_bd_net [get_bd_pins "${p_cnt}/u_sec_ones/q"]  [get_bd_pins "${p_cnt}/s0"]
connect_bd_net [get_bd_pins "${p_cnt}/u_sec_tens/q"]  [get_bd_pins "${p_cnt}/s1"]

# Minutes (00..59): en_min = tc_sec | btn_min_pulse
add_xup $p_cnt xup_or2 u_en_min {CONFIG.DELAY 0}
connect_bd_net [get_bd_pins "${p_cnt}/u_sec_tens/tc"] [get_bd_pins "${p_cnt}/u_en_min/a"]
connect_bd_net [get_bd_pins "${p_cnt}/btn_min_pulse"] [get_bd_pins "${p_cnt}/u_en_min/b"]

create_bcd_mod10 $p_cnt u_min_ones
create_bcd_mod6  $p_cnt u_min_tens

connect_bd_net [get_bd_pins "${p_cnt}/clk"] [get_bd_pins "${p_cnt}/u_min_ones/clk"] [get_bd_pins "${p_cnt}/u_min_tens/clk"]
connect_bd_net [get_bd_pins "${p_cnt}/rst"] [get_bd_pins "${p_cnt}/u_min_ones/rst"] [get_bd_pins "${p_cnt}/u_min_tens/rst"]
connect_bd_net [get_bd_pins "${p_cnt}/u_en_min/y"]    [get_bd_pins "${p_cnt}/u_min_ones/en"]
connect_bd_net [get_bd_pins "${p_cnt}/u_min_ones/tc"] [get_bd_pins "${p_cnt}/u_min_tens/en"]
connect_bd_net [get_bd_pins "${p_cnt}/u_min_ones/q"]  [get_bd_pins "${p_cnt}/m0"]
connect_bd_net [get_bd_pins "${p_cnt}/u_min_tens/q"]  [get_bd_pins "${p_cnt}/m1"]

# Hours (00..23): carry from minutes only on natural second rollover (tc_min & tc_sec)
add_xup $p_cnt xup_and2 u_carry_hr {CONFIG.DELAY 0}
add_xup $p_cnt xup_or2  u_en_hr    {CONFIG.DELAY 0}

connect_bd_net [get_bd_pins "${p_cnt}/u_min_tens/tc"] [get_bd_pins "${p_cnt}/u_carry_hr/a"]
connect_bd_net [get_bd_pins "${p_cnt}/u_sec_tens/tc"] [get_bd_pins "${p_cnt}/u_carry_hr/b"]
connect_bd_net [get_bd_pins "${p_cnt}/u_carry_hr/y"]  [get_bd_pins "${p_cnt}/u_en_hr/a"]
connect_bd_net [get_bd_pins "${p_cnt}/btn_hr_pulse"]  [get_bd_pins "${p_cnt}/u_en_hr/b"]

create_hour_mod24 $p_cnt u_hour_24
connect_bd_net [get_bd_pins "${p_cnt}/clk"]        [get_bd_pins "${p_cnt}/u_hour_24/clk"]
connect_bd_net [get_bd_pins "${p_cnt}/rst"]        [get_bd_pins "${p_cnt}/u_hour_24/rst"]
connect_bd_net [get_bd_pins "${p_cnt}/u_en_hr/y"]  [get_bd_pins "${p_cnt}/u_hour_24/en"]
connect_bd_net [get_bd_pins "${p_cnt}/u_hour_24/h0"] [get_bd_pins "${p_cnt}/h0"]
connect_bd_net [get_bd_pins "${p_cnt}/u_hour_24/h1"] [get_bd_pins "${p_cnt}/h1"]

# ==============================================================================
# Step 5: Hierarchy 3 - display_driver (8-Digit Dual-Group 7-Seg Multiplexer)
# ==============================================================================
set h_disp [create_bd_cell -type hier "/display_driver"]
set p_disp "/display_driver"

create_bd_pin -dir I "${p_disp}/clk"
create_bd_pin -dir I "${p_disp}/rst"
create_bd_pin -dir I "${p_disp}/tick_1khz"
create_bd_pin -dir I -from 3 -to 0 "${p_disp}/h1"
create_bd_pin -dir I -from 3 -to 0 "${p_disp}/h0"
create_bd_pin -dir I -from 3 -to 0 "${p_disp}/m1"
create_bd_pin -dir I -from 3 -to 0 "${p_disp}/m0"
create_bd_pin -dir I -from 3 -to 0 "${p_disp}/s1"
create_bd_pin -dir I -from 3 -to 0 "${p_disp}/s0"

create_bd_pin -dir O "${p_disp}/seg0"
create_bd_pin -dir O "${p_disp}/seg1"
create_bd_pin -dir O "${p_disp}/seg2"
create_bd_pin -dir O "${p_disp}/seg3"
create_bd_pin -dir O "${p_disp}/seg4"
create_bd_pin -dir O "${p_disp}/seg5"
create_bd_pin -dir O "${p_disp}/seg6"
create_bd_pin -dir O "${p_disp}/seg7"
create_bd_pin -dir O -from 7 -to 0 "${p_disp}/segment1"
create_bd_pin -dir O -from 7 -to 0 "${p_disp}/segment2"

# 2-bit synchronous scan counter (00 -> 01 -> 10 -> 11)
add_xup $p_disp xup_dff_en_reset u_scan_q0 {CONFIG.DELAY 1}
add_xup $p_disp xup_dff_en_reset u_scan_q1 {CONFIG.DELAY 1}
add_xup $p_disp xup_inv          u_scan_d0 {CONFIG.DELAY 0}
add_xup $p_disp xup_xor2         u_scan_d1 {CONFIG.DELAY 0}

connect_bd_net [get_bd_pins "${p_disp}/clk"]       [get_bd_pins "${p_disp}/u_scan_q0/clk"]   [get_bd_pins "${p_disp}/u_scan_q1/clk"]
connect_bd_net [get_bd_pins "${p_disp}/rst"]       [get_bd_pins "${p_disp}/u_scan_q0/reset"] [get_bd_pins "${p_disp}/u_scan_q1/reset"]
connect_bd_net [get_bd_pins "${p_disp}/tick_1khz"] [get_bd_pins "${p_disp}/u_scan_q0/en"]    [get_bd_pins "${p_disp}/u_scan_q1/en"]

connect_bd_net [get_bd_pins "${p_disp}/u_scan_q0/q"] [get_bd_pins "${p_disp}/u_scan_d0/a"] [get_bd_pins "${p_disp}/u_scan_d1/b"]
connect_bd_net [get_bd_pins "${p_disp}/u_scan_q1/q"] [get_bd_pins "${p_disp}/u_scan_d1/a"]
connect_bd_net [get_bd_pins "${p_disp}/u_scan_d0/y"] [get_bd_pins "${p_disp}/u_scan_q0/d"]
connect_bd_net [get_bd_pins "${p_disp}/u_scan_d1/y"] [get_bd_pins "${p_disp}/u_scan_q1/d"]

add_concat $p_disp u_scan_sel 2
connect_bd_net [get_bd_pins "${p_disp}/u_scan_q0/q"] [get_bd_pins "${p_disp}/u_scan_sel/In0"]
connect_bd_net [get_bd_pins "${p_disp}/u_scan_q1/q"] [get_bd_pins "${p_disp}/u_scan_sel/In1"]

# 2-to-4 active-HIGH digit select decoder (driving Left seg7..seg4 and Right seg3..seg0 in parallel)
add_xup $p_disp xup_inv  u_ns0 {CONFIG.DELAY 0}
add_xup $p_disp xup_inv  u_ns1 {CONFIG.DELAY 0}
add_xup $p_disp xup_and2 u_en0 {CONFIG.DELAY 0} ;# sel=00 -> seg7 (H1), seg3 (M0)
add_xup $p_disp xup_and2 u_en1 {CONFIG.DELAY 0} ;# sel=01 -> seg6 (H0), seg2 ('-')
add_xup $p_disp xup_and2 u_en2 {CONFIG.DELAY 0} ;# sel=10 -> seg5 ('-'), seg1 (S1)
add_xup $p_disp xup_and2 u_en3 {CONFIG.DELAY 0} ;# sel=11 -> seg4 (M1), seg0 (S0)

connect_bd_net [get_bd_pins "${p_disp}/u_scan_q0/q"] [get_bd_pins "${p_disp}/u_ns0/a"] [get_bd_pins "${p_disp}/u_en1/b"] [get_bd_pins "${p_disp}/u_en3/b"]
connect_bd_net [get_bd_pins "${p_disp}/u_scan_q1/q"] [get_bd_pins "${p_disp}/u_ns1/a"] [get_bd_pins "${p_disp}/u_en2/a"] [get_bd_pins "${p_disp}/u_en3/a"]
connect_bd_net [get_bd_pins "${p_disp}/u_ns0/y"]     [get_bd_pins "${p_disp}/u_en0/b"] [get_bd_pins "${p_disp}/u_en2/b"]
connect_bd_net [get_bd_pins "${p_disp}/u_ns1/y"]     [get_bd_pins "${p_disp}/u_en0/a"] [get_bd_pins "${p_disp}/u_en1/a"]

connect_bd_net [get_bd_pins "${p_disp}/u_en0/y"] [get_bd_pins "${p_disp}/seg7"] [get_bd_pins "${p_disp}/seg3"]
connect_bd_net [get_bd_pins "${p_disp}/u_en1/y"] [get_bd_pins "${p_disp}/seg6"] [get_bd_pins "${p_disp}/seg2"]
connect_bd_net [get_bd_pins "${p_disp}/u_en2/y"] [get_bd_pins "${p_disp}/seg5"] [get_bd_pins "${p_disp}/seg1"]
connect_bd_net [get_bd_pins "${p_disp}/u_en3/y"] [get_bd_pins "${p_disp}/seg4"] [get_bd_pins "${p_disp}/seg0"]

# Shared constants: dummy 4-bit 0 and 8-bit dash pattern 8'b01000000 (64 = segment g only)
add_const $p_disp u_bcd_zero 4 0
add_const $p_disp u_dash_pat 8 64

# Left 4-digit mux & decoder -> segment2[7:0] (seg7=H1, seg6=H0, seg5='-', seg4=M1)
add_xup $p_disp xup_4_to_1_mux_vector u_mux_left {CONFIG.SIZE 4 CONFIG.DELAY 0}
connect_bd_net [get_bd_pins "${p_disp}/h1"]              [get_bd_pins "${p_disp}/u_mux_left/a"]
connect_bd_net [get_bd_pins "${p_disp}/h0"]              [get_bd_pins "${p_disp}/u_mux_left/b"]
connect_bd_net [get_bd_pins "${p_disp}/u_bcd_zero/dout"] [get_bd_pins "${p_disp}/u_mux_left/c"]
connect_bd_net [get_bd_pins "${p_disp}/m1"]              [get_bd_pins "${p_disp}/u_mux_left/d"]
connect_bd_net [get_bd_pins "${p_disp}/u_scan_sel/dout"] [get_bd_pins "${p_disp}/u_mux_left/sel"]

create_bcd_to_7seg $p_disp u_dec_left
connect_bd_net [get_bd_pins "${p_disp}/u_mux_left/y"] [get_bd_pins "${p_disp}/u_dec_left/bcd"]

add_xup $p_disp xup_2_to_1_mux_vector u_dash_left {CONFIG.SIZE 8 CONFIG.DELAY 0}
connect_bd_net [get_bd_pins "${p_disp}/u_dec_left/seg"]  [get_bd_pins "${p_disp}/u_dash_left/a"]
connect_bd_net [get_bd_pins "${p_disp}/u_dash_pat/dout"] [get_bd_pins "${p_disp}/u_dash_left/b"]
connect_bd_net [get_bd_pins "${p_disp}/u_en2/y"]         [get_bd_pins "${p_disp}/u_dash_left/sel"]
connect_bd_net [get_bd_pins "${p_disp}/u_dash_left/y"]   [get_bd_pins "${p_disp}/segment2"]

# Right 4-digit mux & decoder -> segment1[7:0] (seg3=M0, seg2='-', seg1=S1, seg0=S0)
add_xup $p_disp xup_4_to_1_mux_vector u_mux_right {CONFIG.SIZE 4 CONFIG.DELAY 0}
connect_bd_net [get_bd_pins "${p_disp}/m0"]              [get_bd_pins "${p_disp}/u_mux_right/a"]
connect_bd_net [get_bd_pins "${p_disp}/u_bcd_zero/dout"] [get_bd_pins "${p_disp}/u_mux_right/b"]
connect_bd_net [get_bd_pins "${p_disp}/s1"]              [get_bd_pins "${p_disp}/u_mux_right/c"]
connect_bd_net [get_bd_pins "${p_disp}/s0"]              [get_bd_pins "${p_disp}/u_mux_right/d"]
connect_bd_net [get_bd_pins "${p_disp}/u_scan_sel/dout"] [get_bd_pins "${p_disp}/u_mux_right/sel"]

create_bcd_to_7seg $p_disp u_dec_right
connect_bd_net [get_bd_pins "${p_disp}/u_mux_right/y"] [get_bd_pins "${p_disp}/u_dec_right/bcd"]

add_xup $p_disp xup_2_to_1_mux_vector u_dash_right {CONFIG.SIZE 8 CONFIG.DELAY 0}
connect_bd_net [get_bd_pins "${p_disp}/u_dec_right/seg"] [get_bd_pins "${p_disp}/u_dash_right/a"]
connect_bd_net [get_bd_pins "${p_disp}/u_dash_pat/dout"] [get_bd_pins "${p_disp}/u_dash_right/b"]
connect_bd_net [get_bd_pins "${p_disp}/u_en1/y"]         [get_bd_pins "${p_disp}/u_dash_right/sel"]
connect_bd_net [get_bd_pins "${p_disp}/u_dash_right/y"]  [get_bd_pins "${p_disp}/segment1"]

# ==============================================================================
# Step 6: Top-Level Wiring Between Hierarchies and External Ports
# ==============================================================================
connect_bd_net [get_bd_ports sys_clk_in] \
    [get_bd_pins "${p_ctrl}/sys_clk_in"] [get_bd_pins "${p_cnt}/clk"] [get_bd_pins "${p_disp}/clk"]
connect_bd_net [get_bd_ports sys_rst_n]  [get_bd_pins "${p_ctrl}/sys_rst_n"]
connect_bd_net [get_bd_ports sw0]        [get_bd_pins "${p_ctrl}/sw0"] [get_bd_ports ld1_1]
connect_bd_net [get_bd_ports sw7]        [get_bd_pins "${p_ctrl}/sw7"] [get_bd_ports ld1_7]
connect_bd_net [get_bd_ports btn]        [get_bd_pins "${p_ctrl}/btn"]

connect_bd_net [get_bd_pins "${p_ctrl}/rst"] \
    [get_bd_pins "${p_cnt}/rst"] [get_bd_pins "${p_disp}/rst"]
connect_bd_net [get_bd_pins "${p_ctrl}/en_sec"]            [get_bd_pins "${p_cnt}/en_sec"]
connect_bd_net [get_bd_pins "${p_ctrl}/btn_hr_pulse"]      [get_bd_pins "${p_cnt}/btn_hr_pulse"]
connect_bd_net [get_bd_pins "${p_ctrl}/btn_min_pulse"]     [get_bd_pins "${p_cnt}/btn_min_pulse"]
connect_bd_net [get_bd_pins "${p_ctrl}/btn_sec_clr_pulse"] [get_bd_pins "${p_cnt}/btn_sec_clr_pulse"]
connect_bd_net [get_bd_pins "${p_ctrl}/tick_1khz"]         [get_bd_pins "${p_disp}/tick_1khz"]
connect_bd_net [get_bd_pins "${p_ctrl}/clk_1hz_led"]       [get_bd_ports ld1_0]

connect_bd_net [get_bd_pins "${p_cnt}/h1"] [get_bd_pins "${p_disp}/h1"]
connect_bd_net [get_bd_pins "${p_cnt}/h0"] [get_bd_pins "${p_disp}/h0"]
connect_bd_net [get_bd_pins "${p_cnt}/m1"] [get_bd_pins "${p_disp}/m1"]
connect_bd_net [get_bd_pins "${p_cnt}/m0"] [get_bd_pins "${p_disp}/m0"]
connect_bd_net [get_bd_pins "${p_cnt}/s1"] [get_bd_pins "${p_disp}/s1"]
connect_bd_net [get_bd_pins "${p_cnt}/s0"] [get_bd_pins "${p_disp}/s0"]

for {set i 0} {$i < 8} {incr i} {
    connect_bd_net [get_bd_pins "${p_disp}/seg${i}"] [get_bd_ports "seg${i}"]
}
connect_bd_net [get_bd_pins "${p_disp}/segment1"] [get_bd_ports segment1]
connect_bd_net [get_bd_pins "${p_disp}/segment2"] [get_bd_ports segment2]

# ==============================================================================
# Step 7: Layout, Validate, Save BD, Create HDL Wrapper & Add Untouched lab0.xdc
# ==============================================================================
regenerate_bd_layout
validate_bd_design
save_bd_design

set bd_file [get_files "${proj_name}.bd"]
set_property synth_checkpoint_mode None $bd_file
generate_target all $bd_file

set wrapper_path [make_wrapper -files $bd_file -top]
add_files -norecurse $wrapper_path
set_property top "${proj_name}_wrapper" [current_fileset]
update_compile_order -fileset sources_1

# Copy untouched lab0.xdc into project directory (ASCII path) and add to constrs_1
if {[file exists $xdc_src_file]} {
    set xdc_dst_file [file join $proj_dir "lab0.xdc"]
    file copy -force $xdc_src_file $xdc_dst_file
    add_files -fileset constrs_1 -norecurse $xdc_dst_file
    puts "INFO: Added untouched constraints file: $xdc_dst_file"
} else {
    puts "WARNING: Could not find lab0.xdc at '$xdc_src_file'. Please add lab0.xdc manually to constrs_1."
}

# ==============================================================================
# Step 8: Run Synthesis, Implementation & Bitstream Generation (Optional)
# ==============================================================================
if {$run_bitstream} {
    puts "INFO: Running Synthesis (synth_1)..."
    launch_runs synth_1 -jobs 4
    wait_on_run synth_1
    if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
        error "ERROR: Synthesis failed! Check synth_1 log."
    }

    puts "INFO: Running Implementation & Bitstream Generation (impl_1)..."
    launch_runs impl_1 -to_step write_bitstream -jobs 4
    wait_on_run impl_1
    if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
        error "ERROR: Implementation / Bitstream generation failed! Check impl_1 log."
    }

    set bit_file [file join $proj_dir "${proj_name}.runs" "impl_1" "${proj_name}_wrapper.bit"]
    puts "=============================================================================="
    puts "SUCCESS! EGO1 Clock project built and bitstream generated:"
    puts "  Project  : ${proj_dir}/${proj_name}.xpr"
    puts "  Bitstream: ${bit_file}"
    puts "=============================================================================="
} else {
    puts "=============================================================================="
    puts "SUCCESS! EGO1 Clock Block Design created at: ${proj_dir}/${proj_name}.xpr"
    puts "Run 'Generate Bitstream' in Vivado GUI when ready."
    puts "=============================================================================="
}
