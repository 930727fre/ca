#!/bin/tcsh
# Build the submission zip. Run inside ~/HW5 :  tcsh pack.sh
# Result: out/pack_<time>/HDL_HW5_M153040029.zip   (nothing is deleted or overwritten)
set ROOT = $cwd
set NAME = HDL_HW5_M153040029
set IMG  = $ROOT/pre_sim/out/full
set SYN  = $ROOT/syn/out/full

foreach f (rtl/CONV_TOP.v tb/tb_CONV_TOP.v syn/out/full/CONV_TOP_syn.v pre_sim/out/full.run post_sim/out/full/comp.log)
    if (! -e $ROOT/$f) then
        echo "ERROR: $ROOT/$f not found, run this inside ~/HW5"
        exit 1
    endif
end

# images must all match the golden checksums
set BAD = 0
foreach f (`awk '{print $3}' $ROOT/pre_sim/golden.cksum`)
    set want = `grep " $f"'$' $ROOT/pre_sim/golden.cksum`
    set got  = (0 0 none)
    if (-e $IMG/$f) then
        set got = `cd $IMG && cksum $f`
    endif
    if ("$got" != "$want") @ BAD++
end
if ($BAD != 0) then
    echo "ERROR: $BAD images are missing or wrong"
    exit 1
endif

# netlist must be newer than every RTL file's last change, and post-sim must have passed
set NEWER = `find $ROOT/rtl -name "*.v" -newer $SYN/CONV_TOP_syn.v | wc -l`
if ($NEWER != 0) echo "WARNING: some RTL files are newer than the netlist (an unzip can also cause this)"
set NDONE = `find $ROOT/post_sim/out/full -name DONE | wc -l`
if ($NDONE != 32) then
    echo "ERROR: full post-sim incomplete ($NDONE/32 jobs)"
    exit 1
endif
set NVIO = `find $ROOT/post_sim/out/full -name sim.log -exec grep -i "timing violation" '{}' \; | wc -l`
if ($NVIO != 0) then
    echo "ERROR: $NVIO timing violations in post-sim"
    exit 1
endif
# the netlist must be the one that was simulated
set NEWER = `find $SYN/CONV_TOP_syn.v -newer $ROOT/post_sim/out/full/comp.log | wc -l`
if ($NEWER != 0) then
    echo "ERROR: netlist is newer than the post-sim"
    exit 1
endif

set TOP = $ROOT/out/pack_`date +%m%d_%H%M%S`
set D   = $TOP/$NAME
mkdir -p $D/gate_level $D/syn_report
cp -r $ROOT/rtl $ROOT/tb $ROOT/data $D
cp -r $IMG/layer1 $IMG/layer2 $D
cp $SYN/CONV_TOP_syn.v $D/gate_level
cp $SYN/1.timing_report.txt $SYN/2.area_report.txt $D/syn_report

# process files must never be submitted
set NPDK = `find $D -name "*N16ADFP*" -o -name "*.db" -o -name "*.lib" -o -name "*.lef" | wc -l`
if ($NPDK != 0) then
    echo "ERROR: process files found in the package"
    exit 1
endif

cd $TOP
zip -qr $NAME.zip $NAME
if ($status != 0) then
    echo "ERROR: zip failed"
    exit 1
endif
echo "layer1: `ls $D/layer1 | wc -l` images, layer2: `ls $D/layer2 | wc -l` images"
ls $D
ls -lh $TOP/$NAME.zip
