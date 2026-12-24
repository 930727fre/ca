#!/bin/tcsh
# Post-sim of all 128 images, split into 32 jobs of 4 images. Run inside ~/HW5/post_sim :
#   mkdir -p out
#   nohup tcsh post_sim_full.sh [workers] [period_ns] >& out/full.run &     (default 4, 1.0)
# Run it again after an interruption: images that already match the golden ones are skipped.
# Everything generated stays in post_sim/out/full/ . Progress: tcsh post_sim_status.sh

set ROOT = $cwd:h
set GATE = $ROOT/syn/out/full
set OUT  = $ROOT/post_sim/out/full
set ME   = $ROOT/post_sim/post_sim_full.sh
set GOLD = $ROOT/pre_sim/golden.cksum
if (! $?STD_V) set STD_V = /cad/CBDK/ADFP/Executable_Package/Collaterals/IP/stdcell/N16ADFP_StdCell/VERILOG/N16ADFP_StdCell.v

# ------------------------------------------------------------ worker (started by this script)
if ($#argv == 3) then
    if ("$argv[1]" == "worker") then
        set K = $argv[2]
        set N = $argv[3]
        # job 0-15: layer 2 group 0-15 (16 passes each), job 16-31: layer 1 group 0-15 (1 pass each)
        set J = $K
        while ($J < 32)
            if ($J < 16) then
                set L = 2
                set G = $J
                set P = conv2_cat_VGG
            else
                set L = 1
                @ G = $J - 16
                set P = cat_VGG
            endif
            set D = $OUT/job_L${L}_G$G
            mkdir -p $D/layer1 $D/layer2
            cd $D
            ln -sf $GATE/CONV_TOP_syn.sdf CONV_TOP.sdf
            foreach TRY (check run)
                if ("$TRY" == "run") then
                    echo "`date +%H:%M` worker ${K} : start layer $L group $G"
                    # +vcs+lic+wait : queue for a license instead of failing
                    ../simv +vcs+lic+wait +DATA=$ROOT/data +L1_BMP=$OUT/l1_in +ONLY_LAYER=$L +ONLY_GROUP=$G >& sim.log
                endif
                set OK = 0
                foreach i (0 1 2 3)
                    @ c = $G * 4 + $i
                    set f = layer$L/$P$c.bmp
                    set want = `grep " $f"'$' $GOLD`
                    set got  = (0 0 none)
                    if (-e $f) set got = `cksum $f`
                    if ("$got" == "$want") @ OK++
                end
                if ($OK == 4) break
            end
            set NP = 0
            if (-e sim.log) set NP = `grep -c "^ALL PASS" sim.log`
            if ($OK == 4 && $NP == 1) then
                echo "`date +%H:%M` worker ${K} : layer $L group $G OK"
                echo "L$L G$G" > DONE
            else
                echo "`date +%H:%M` worker ${K} : layer $L group $G FAIL"
                tcsh $ROOT/scripts/notify.sh "hdl hw5 postsim L$L G$G FAIL"
            endif
            @ J = $J + $N
        end
        exit 0
    endif
endif

# ------------------------------------------------------------ main
set NW = 4
set PERIOD = 1.0
if ($#argv >= 1) then
    set NW = $argv[1]
endif
if ($#argv >= 2) then
    set PERIOD = "$argv[2]"
endif
foreach f ($GATE/CONV_TOP_syn.v $GATE/CONV_TOP_syn.sdf $ROOT/tb/tb_CONV_TOP.v $ROOT/pre_sim/out/full/layer1/cat_VGG63.bmp $STD_V $ME)
    if (! -e $f) then
        echo "ERROR: $f not found, run this inside the post_sim folder"
        exit 1
    endif
end
set NRUN = `ps -ww -u $USER -o args | grep "L1_BMP=$OUT/l1_in" | grep -vc grep`
if ($NRUN > 0) then
    echo "ERROR: already running ($NRUN simv)"
    exit 1
endif

mkdir -p $OUT/l1_in
cp $ROOT/pre_sim/out/full/layer1/*.bmp $OUT/l1_in
cd $OUT
ln -sf $GATE/CONV_TOP_syn.sdf CONV_TOP.sdf
if (-e simv) mv simv simv.old
vcs -sverilog +full64 -error=noMPD +neg_tchk +maxdelays -o simv \
    +define+GATE +define+PERIOD=$PERIOD \
    $ROOT/tb/tb_CONV_TOP.v $GATE/CONV_TOP_syn.v -v $STD_V >& comp.log
if (! -x simv) then
    echo "ERROR: compile failed, see post_sim/out/full/comp.log"
    tcsh $ROOT/scripts/notify.sh "hdl hw5 postsim-full FAIL compile"
    exit 1
endif

set T0 = `date +%s`
cd $ROOT/post_sim
set K = 0
while ($K < $NW)
    nohup tcsh $ME worker $K $NW >>& $OUT/worker$K.log &
    @ K++
    sleep 5
end
wait
set T1 = `date +%s`

@ hh = ($T1 - $T0) / 3600
@ mm = (($T1 - $T0) % 3600) / 60
set ND = `find $OUT -name DONE | wc -l`
@ IMGS = $ND * 4
set NVIO = `find $OUT -name sim.log -exec grep -i "timing violation" '{}' \; | wc -l`
set RES = FAIL
if ($ND == 32) set RES = OK
set H = `hostname`
if ("$H" == "DTrump") set H = 154
set MSG = "hdl hw5 postsim-full@$H $RES ${hh}h${mm}m img$IMGS/128 vio$NVIO"
echo "$MSG"
tcsh $ROOT/scripts/notify.sh "$MSG"
