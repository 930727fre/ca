#!/bin/tcsh
# Synthesis. Run inside ~/HW5/syn :
#   tcsh syn.sh peg  [period_ns]    one PEGroup only (trial, to estimate the full run)
#   tcsh syn.sh full [period_ns]    whole CONV_TOP
# Default period 0.95 ns: 50 ps margin below the 1.0 ns used in post-sim.
# (At 1.0 ns the slack was +0.00016 ns and the full post-sim had setup violations.) Everything generated stays in syn/out/<mode>/

if ($#argv < 1) then
    echo "usage: tcsh syn.sh peg|full [period_ns]"
    exit 1
endif
set MODE = "$argv[1]"
if ("$MODE" == "peg") then
    setenv SYN_TOP PEGroup
else if ("$MODE" == "full") then
    setenv SYN_TOP CONV_TOP
else
    echo "usage: tcsh syn.sh peg|full [period_ns]"
    exit 1
endif
setenv SYN_PERIOD 0.95
if ($#argv >= 2) then
    setenv SYN_PERIOD "$argv[2]"
endif
if (! $?LIB_DIR) setenv LIB_DIR /cad/CBDK/ADFP/Executable_Package/Collaterals/IP/stdcell/N16ADFP_StdCell/CCS
setenv HW5_ROOT $cwd:h

foreach f ($HW5_ROOT/syn/dc.tcl $HW5_ROOT/rtl/CONV_TOP.v $LIB_DIR/N16ADFP_StdCellss0p72vm40c_ccs.db)
    if (! -e $f) then
        echo "ERROR: $f not found"
        exit 1
    endif
end

set H = `hostname`
if ("$H" == "DTrump") set H = 154

mkdir -p out/$MODE
cd out/$MODE
set T0 = `date +%s`
# stdin from /dev/null: if dc.tcl hits an error DC quits instead of waiting at the prompt
dc_shell -f $HW5_ROOT/syn/dc.tcl < /dev/null |& tee dc.log
set T1 = `date +%s`

@ hh = ($T1 - $T0) / 3600
@ mm = (($T1 - $T0) % 3600) / 60
set EL = "${hh}h${mm}m"

echo "=============================="
set NDONE = `grep -c "^SYN_DONE" dc.log`
if ($NDONE > 0 && -e ${SYN_TOP}_syn.v) then
    set SLACK = `awk '/slack \(/ {printf "%+.3f", $NF; exit}' 1.timing_report.txt`
    set AREA  = `awk '/^Total cell area/ {print $NF; exit}' 2.area_report.txt`
    set MSG = "hdl hw5 syn-${MODE}@$H OK $EL slack$SLACK"
    echo "period $SYN_PERIOD ns, slack $SLACK ns, total cell area $AREA"
else
    set MSG = "hdl hw5 syn-${MODE}@$H FAIL $EL"
    grep -n "^Error" dc.log | head -5
endif
echo "$MSG"
tcsh $HW5_ROOT/scripts/notify.sh "$MSG"
