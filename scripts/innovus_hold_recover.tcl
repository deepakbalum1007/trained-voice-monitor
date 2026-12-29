# Run in a fresh session: innovus -files ./innovus_hold_recover.tcl
# Restore the clock tree BEFORE the 19,698-cell hold-repair expansion.
# Uncertainty budgets are explicit prototype assumptions, not measured jitter.
# If the organizer requires 1 ns HOLD uncertainty, retain that requirement and
# redesign/resize accordingly; do not use this provisional budget for signoff.
set vh_project [file dirname [file normalize [info script]]]
set vh_checkpoint ""
set vh_latest -1
foreach candidate [glob -nocomplain [file join $vh_project innovus_runs cts_* voice_monitor_cts_raw.enc.dat]] {
    if {[file isdirectory $candidate] && [file mtime $candidate] > $vh_latest} {
        set vh_latest [file mtime $candidate]
        set vh_checkpoint $candidate
    }
}
if {$vh_checkpoint eq ""} {error "The saved raw CTS checkpoint was not found. Send this error; do not restore the 95%-density design."}
set vh_stamp [clock format [clock seconds] -format %Y%m%d_%H%M%S]
set vh_out [file join $vh_project innovus_runs cts_recovered_${vh_stamp}_[pid]]
file mkdir $vh_out
puts "VOICE HOLD RECOVERY: restoring $vh_checkpoint"
puts "VOICE HOLD RECOVERY OUTPUT: $vh_out"
restoreDesign $vh_checkpoint voice_monitor
setDesignMode -process 45
set_interactive_constraint_modes {VOICE_FUNC}
set_propagated_clock [all_clocks]
set_clock_uncertainty -setup 1.0 [all_clocks]
set_clock_uncertainty -hold 0.1 [all_clocks]
puts "PROTOTYPE ASSUMPTIONS: setup uncertainty 1.0 ns, hold uncertainty 0.1 ns. Actual clock jitter and corner coverage remain unverified."
timeDesign -postCTS -hold -outDir [file join $vh_out hold_before_repair]
optDesign -postCTS -hold
globalNetConnect VDD -type pgpin -pin VDD -inst *
globalNetConnect VSS -type pgpin -pin VSS -inst *
sroute -nets {VDD VSS} -connect {corePin floatingStripe} \
    -allowLayerChange 1 -allowJogging 1 \
    -layerChangeRange {Metal1 Metal6} -targetViaLayerRange {Metal1 Metal6}
saveDesign [file join $vh_out voice_monitor_cts_recovered.enc]
report_ccopt_clock_trees -file [file join $vh_out clock_trees.rpt]
report_ccopt_skew_groups -file [file join $vh_out clock_skew.rpt]
checkPlace > [file join $vh_out placement_check.rpt]
verifyConnectivity -nets {VDD VSS} -type special > [file join $vh_out power_connectivity.rpt]
verifyGeometry > [file join $vh_out geometry.rpt]
timeDesign -postCTS -outDir [file join $vh_out timing_setup]
timeDesign -postCTS -hold -outDir [file join $vh_out timing_hold]
puts "VOICE HOLD RECOVERY CHECKS FINISHED"
puts "REPORT DIRECTORY: $vh_out"
puts "Only accept this prototype after reviewing hold/setup, density, geometry and connectivity."
