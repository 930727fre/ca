# HDL HW5 — VGG-16 conv1_1 / conv1_2 accelerator

Run each step inside its own folder. Everything generated goes to that folder's `out/`.
The defaults below are the settings that produced the submitted results; no arguments are needed.

| Step | Command | Default | Time on 154 |
|---|---|---|---|
| Pre-sim, 128 images | `cd pre_sim; tcsh pre_sim.sh full` | – | 4 min |
| Synthesis | `cd syn; tcsh syn.sh full` | 0.95 ns | 6 min |
| Post-sim, layer 1 first 4 images | `cd post_sim; tcsh post_sim.sh` | 1.0 ns | 8 min |
| Post-sim, 128 images | `cd post_sim; tcsh post_sim_full.sh` | 4 jobs, 1.0 ns | 9.4 h |
| Post-sim progress | `cd post_sim; tcsh post_sim_status.sh` | – | – |
| Submission folder | `tcsh pack.sh` | – | – |

Long runs: `mkdir -p out; nohup tcsh <script> >& out/<name>.run &`

## Why these settings
- **Synthesis 0.95 ns, post-sim 1.0 ns.** Synthesized at 1.0 ns the slack was +0.00016 ns, and the
  full post-sim had 140 setup violations on `acc_reg[35]` in layer 2. 0.95 ns leaves 50 ps of margin.
- **I/O constraints are half a cycle each**, because the testbench drives and samples on the negative
  edge. Any input-to-output combinational path therefore has 0 ns and can never meet timing:
  `first`, `last` and `bias` are registered in `CONV_TOP` for this reason.
- **No waveform dump.** Gate-level dumps of the full run reach hundreds of GB; the assignment does not
  ask for waveforms. Use `+define+FSDB` with a short run only if one is needed.
- **Post-sim is split into 32 jobs** and can be restarted: images that already match are skipped.
  Move `post_sim/out/full` away first if the netlist changed.

## Notifications
Scripts send a one-line Telegram message when they finish if `TELEGRAM_BOT_TOKEN` and
`TELEGRAM_CHAT_ID` are set (tcsh: `setenv NAME "value"`). Without them they only print a warning.

## Results
| | |
|---|---|
| Pre-sim | 128/128 images match the golden model |
| Synthesis | 0.95 ns, slack +0.000005 ns, area 56,577.7 µm² |
| Post-sim | 128/128 images at 1.0 ns, 0 timing violations |
