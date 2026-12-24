#!/bin/tcsh
# Clean rerun: pre-sim (full) -> synthesis (full) -> post-sim. Run inside ~/HW5 :
#   mkdir -p out
#   nohup tcsh run_all.sh >& out/run_all.log &
# Synthesis uses the syn.sh default (0.95 ns), post-sim runs at 1.0 ns.
# Old results are MOVED to ~/HW5_backup/<time>/, nothing is deleted.
# Stops at the first step that fails, or if synthesis has negative slack.

set ROOT = $cwd
set PERIOD = 1.0
foreach f (pre_sim/pre_sim.sh syn/syn.sh post_sim/post_sim.sh scripts/notify.sh)
    if (! -e $ROOT/$f) then
        echo "ERROR: $ROOT/$f not found, run this inside ~/HW5"
        exit 1
    endif
end

# refuse to move files under a running job of this project
set NRUN = `ps -ww -u $USER -o args | grep -E "DATA=$ROOT/data|$ROOT/syn/dc.tcl" | grep -vc grep`
if ($NRUN > 0) then
    echo "ERROR: $NRUN simulation/synthesis job(s) of this project still running:"
    ps -ww -u $USER -o pid,etime,args | grep -E "DATA=$ROOT/data|$ROOT/syn/dc.tcl" | grep -v grep
    exit 1
endif

set BK = ~/HW5_backup/`date +%m%d_%H%M%S`
foreach f (pre_sim/out syn/out post_sim/out post_sim/post.run)
    if (-e $ROOT/$f) then
        mkdir -p $BK/$f:h
        mv $ROOT/$f $BK/$f
        echo "moved $f -> $BK/$f"
    endif
end
mkdir -p $ROOT/out

echo "######## 1/3 pre-sim"
cd $ROOT/pre_sim
tcsh pre_sim.sh full |& tee $ROOT/out/1_pre_sim.log
set N = `grep -c "^hdl hw5 presim-full@.* OK " $ROOT/out/1_pre_sim.log`
if ($N != 1) then
    echo "STOP: pre-sim did not pass"
    exit 1
endif

echo "######## 2/3 synthesis"
cd $ROOT/syn
tcsh syn.sh full |& tee $ROOT/out/2_syn.log
set N = `grep -c "^hdl hw5 syn-full@.* OK " $ROOT/out/2_syn.log`
if ($N != 1) then
    echo "STOP: synthesis failed"
    exit 1
endif
set N = `grep -c "^hdl hw5 syn-full@.* slack-" $ROOT/out/2_syn.log`
if ($N != 0) then
    echo "STOP: negative slack"
    tcsh $ROOT/scripts/notify.sh "hdl hw5 all STOP slack<0"
    exit 1
endif

echo "######## 3/3 post-sim"
cd $ROOT/post_sim
tcsh post_sim.sh $PERIOD |& tee $ROOT/out/3_post_sim.log

echo "######## summary"
grep -h "^hdl hw5 " $ROOT/out/1_pre_sim.log $ROOT/out/2_syn.log $ROOT/out/3_post_sim.log
