#!/bin/tcsh
# Pre-sim (RTL). Run inside ~/HW5/pre_sim :
#   tcsh pre_sim.sh quick    layer 1, first 4 output images only
#   tcsh pre_sim.sh full     layer 1 + layer 2, all 128 images
# Everything generated stays in pre_sim/out/<mode>/

if ($#argv != 1) then
    echo "usage: tcsh pre_sim.sh quick|full"
    exit 1
endif
set MODE = $argv[1]
if ("$MODE" == "quick") then
    set ARGS = "+L1_GROUPS=1"
else if ("$MODE" == "full") then
    set ARGS = "+L1_GROUPS=16 +L2_GROUPS=16"
else
    echo "usage: tcsh pre_sim.sh quick|full"
    exit 1
endif

set ROOT = $cwd:h
foreach f (rtl/CONV_TOP.v tb/tb_CONV_TOP.v data/cat224.bmp pre_sim/golden.cksum)
    if (! -e $ROOT/$f) then
        echo "ERROR: $ROOT/$f not found, run this inside the pre_sim folder"
        exit 1
    endif
end

mkdir -p out/$MODE/layer1 out/$MODE/layer2
cd out/$MODE
rm -f simv sim.log comp.log

vcs -sverilog +full64 -o simv \
    $ROOT/tb/tb_CONV_TOP.v \
    $ROOT/rtl/CONV_TOP.v $ROOT/rtl/Ctrl.v $ROOT/rtl/LineBuffer.v \
    $ROOT/rtl/PEGroup.v $ROOT/rtl/PE.v $ROOT/rtl/AdderTree.v $ROOT/rtl/ReLU.v \
    |& tee comp.log
if (! -x simv) then
    echo "ERROR: compile failed, see out/$MODE/comp.log"
    exit 1
endif

set T0 = `date +%s`
date
./simv +DATA=$ROOT/data $ARGS |& tee sim.log
date

# compare the images with checksums from an independent golden model
set OK = 0
set BAD = 0
foreach f (`awk '{print $3}' $ROOT/pre_sim/golden.cksum`)
    if ("$MODE" == "quick") then
        set n = `echo $f | sed 's/[^0-9]*[0-9][^0-9]*//; s/[^0-9]//g'`
        if ($f:h != layer1 || $n > 3) continue
    endif
    set want = `grep " $f"'$' $ROOT/pre_sim/golden.cksum`
    set got  = (0 0 none)
    if (-e $f) set got = `cksum $f`
    if ("$got" == "$want") then
        @ OK++
    else
        @ BAD++
        echo "DIFF: $f"
    endif
end

echo "=============================="
grep -E "^ALL PASS|^FAIL|^ERROR" sim.log
echo "images same as golden: $OK, different: $BAD"

# one-line telegram message
set T1 = `date +%s`
@ hh = ($T1 - $T0) / 3600
@ mm = (($T1 - $T0) % 3600) / 60
set RES = FAIL
set NPASS = `grep -c "^ALL PASS" sim.log`
if ($NPASS == 1 && $BAD == 0) set RES = OK
set H = `hostname`
if ("$H" == "DTrump") set H = 154
@ TOT = $OK + $BAD
set MSG = "hdl hw5 presim-${MODE}@$H $RES ${hh}h${mm}m img$OK/$TOT"
echo "$MSG"
tcsh $ROOT/scripts/notify.sh "$MSG"
