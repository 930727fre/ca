#!/bin/tcsh
# Post-sim (DC netlist + SDF): layer 1, first 4 output images. Run inside ~/HW5/post_sim :
#   tcsh post_sim.sh [period_ns]     default 1.0, must be >= the synthesis period
# Everything generated stays in post_sim/out/

set PERIOD = 1.0
if ($#argv >= 1) then
    set PERIOD = "$argv[1]"
endif
set ROOT = $cwd:h
set GATE = $ROOT/syn/out/full
if (! $?STD_V) set STD_V = /cad/CBDK/ADFP/Executable_Package/Collaterals/IP/stdcell/N16ADFP_StdCell/VERILOG/N16ADFP_StdCell.v

foreach f ($GATE/CONV_TOP_syn.v $GATE/CONV_TOP_syn.sdf $ROOT/tb/tb_CONV_TOP.v $STD_V)
    if (! -e $f) then
        echo "ERROR: $f not found"
        exit 1
    endif
end

mkdir -p out/layer1 out/layer2
cd out
rm -f simv sim.log comp.log
# the testbench annotates ./CONV_TOP.sdf
ln -sf $GATE/CONV_TOP_syn.sdf CONV_TOP.sdf

vcs -sverilog +full64 -error=noMPD +neg_tchk +maxdelays -o simv \
    +define+GATE +define+PERIOD=$PERIOD \
    $ROOT/tb/tb_CONV_TOP.v $GATE/CONV_TOP_syn.v -v $STD_V |& tee comp.log
if (! -x simv) then
    echo "ERROR: compile failed, see post_sim/out/comp.log"
    exit 1
endif

set T0 = `date +%s`
./simv +DATA=$ROOT/data +L1_GROUPS=1 |& tee sim.log
set T1 = `date +%s`

set OK = 0
foreach n (0 1 2 3)
    set f = layer1/cat_VGG$n.bmp
    set want = `grep " $f"'$' $ROOT/pre_sim/golden.cksum`
    set got  = (0 0 none)
    if (-e $f) set got = `cksum $f`
    if ("$got" == "$want") @ OK++
end
set NVIO = `grep -ci "timing violation" sim.log`
set NPASS = `grep -c "^ALL PASS" sim.log`

@ hh = ($T1 - $T0) / 3600
@ mm = (($T1 - $T0) % 3600) / 60
set RES = FAIL
if ($NPASS == 1 && $OK == 4) set RES = OK
set H = `hostname`
if ("$H" == "DTrump") set H = 154
echo "=============================="
grep -E "^ALL PASS|^FAIL|^ERROR" sim.log
grep -i "sdf" comp.log sim.log | tail -3
echo "period $PERIOD ns, images same as golden: $OK/4, timing violation lines: $NVIO"
set MSG = "hdl hw5 postsim@$H $RES ${hh}h${mm}m img$OK/4 vio$NVIO"
echo "$MSG"
tcsh $ROOT/scripts/notify.sh "$MSG"
