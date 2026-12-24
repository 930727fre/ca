#!/bin/tcsh
# Progress of post_sim_full.sh. Run inside ~/HW5/post_sim :  tcsh post_sim_status.sh
set OUT = $cwd/out/full
if (! -d $OUT) then
    echo "ERROR: $OUT not found"
    exit 1
endif
set NS = `ps -ww -u $USER -o args | grep "L1_BMP=$OUT/l1_in" | grep -vc grep`
set ND = `find $OUT -name DONE | wc -l`
set NF = `cat $OUT/worker*.log | grep -c FAIL`
date
echo "simv processes: $NS, jobs done: $ND/32, FAIL lines: $NF"
foreach d ($OUT/job_*)
    if (! -e $d/DONE && -e $d/sim.log) then
        set NPASS = `grep -c "pass .* done" $d/sim.log`
        set NSDF  = `grep -c "SDF annotation" $d/sim.log`
        set STATE = "starting"
        if ($NSDF > 0) set STATE = "simulating"
        set NLIC = `grep -ci "licen[sc]e.*\(wait\|queue\|fail\|unable\|not avail\)" $d/sim.log`
        if ($NLIC > 0 && $NSDF == 0) set STATE = "waiting for license"
        echo "$d:t : $STATE, passes done $NPASS"
    endif
end
