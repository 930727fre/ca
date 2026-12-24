# HW5 synthesis. Called by syn.sh, which sets the environment variables below.
set ROOT   $env(HW5_ROOT)
set Top    $env(SYN_TOP)
set Period $env(SYN_PERIOD)
set LibDir $env(LIB_DIR)

# ---- library setup, same as HW2 ----
set search_path       "$LibDir $search_path"
set target_library    "N16ADFP_StdCellss0p72vm40c_ccs.db N16ADFP_StdCellff0p88v125c_ccs.db"
set link_library      "* $target_library dw_foundation.sldb"
set symbol_library    "generic.sdb"
set synthetic_library "dw_foundation.sldb"
set verilogout_no_tri true

define_design_lib WORK -path ./WORK

# ---- read design ----
set files {}
foreach m {AdderTree PE PEGroup LineBuffer ReLU Ctrl CONV_TOP} { lappend files $ROOT/rtl/$m.v }
analyze -format verilog $files
elaborate $Top
current_design $Top
link
check_design > check_design.txt

# ---- constraints (ns) ----
# The testbench changes inputs and samples outputs on the negative clock edge,
# so I/O paths get half a cycle.
create_clock -name clk -period $Period [get_ports clk]
set_dont_touch_network [get_clocks clk]
set_input_delay  [expr $Period/2.0] -clock clk [remove_from_collection [all_inputs] [get_ports clk]]
set_output_delay [expr $Period/2.0] -clock clk [all_outputs]

set_operating_conditions -min_library N16ADFP_StdCellff0p88v125c_ccs -min ff0p88v125c \
                         -max_library N16ADFP_StdCellss0p72vm40c_ccs -max ss0p72vm40c
set_wire_load_model -name ZeroWireload -library N16ADFP_StdCellss0p72vm40c_ccs
set_wire_load_mode top
set hlo_resource_allocation area_only

compile

# checkpoint first: everything below can be redone from this file
write -hierarchy -format ddc -output ${Top}_compiled.ddc

# ---- naming, same as HW2 ----
set bus_inference_style {%s[%d]}
set bus_naming_style {%s[%d]}
set hdlout_internal_busses true
change_names -hierarchy -rule verilog
define_name_rules name_rule -allowed "A-Z a-z 0-9 _" -max_length 255 -type cell
define_name_rules name_rule -allowed "A-Z a-z 0-9 _[]" -max_length 255 -type net
define_name_rules name_rule -map {{"\\*cell\\*""cell"}}
define_name_rules name_rule -case_insensitive
change_names -hierarchy -rules name_rule
remove_unconnected_ports -blast_buses [get_cells -hierarchical *]

# ---- reports ----
report_timing -path full -delay max -significant_digits 6 -max_paths 1 -nworst 1 > 1.timing_report.txt
report_area -hier -nosplit > 2.area_report.txt
report_power -analysis_effort low > 3.power_report.txt
report_qor > 4.qor_report.txt
report_constraint -all_violators > 5.violators.txt

# ---- outputs ----
write -hierarchy -format ddc -output ${Top}_syn.ddc
write -format verilog -hierarchy -output ${Top}_syn.v
write_sdf -significant_digits 6 -version 2.1 -context verilog ${Top}_syn.sdf
write_sdc ${Top}_syn.sdc
echo "SYN_DONE"
exit
