# Run in a fresh configured Cadence terminal session:
# innovus -files ./innovus_cts.tcl
# Typical-corner prototype CTS; still uses approximate RC, not signoff.
set vc_project [file dirname [file normalize [info script]]]
set vc_checkpoint ""
set vc_latest -1
foreach candidate [glob -nocomplain [file join $vc_project innovus_runs prects_fix_* *.enc.dat]] {
    if {[file isdirectory $candidate] && [file mtime $candidate] > $vc_latest} {
        set vc_latest [file mtime $candidate]
        set vc_checkpoint $candidate
    }
}
if {$vc_checkpoint eq ""} {error "No repaired pre-CTS checkpoint found under $vc_project/innovus_runs"}
set vc_stamp [clock format [clock seconds] -format %Y%m%d_%H%M%S]
set vc_out [file join $vc_project innovus_runs cts_${vc_stamp}_[pid]]
file mkdir $vc_out
puts "VOICE CTS: restoring $vc_checkpoint"
puts "VOICE CTS OUTPUT: $vc_out"
restoreDesign $vc_checkpoint voice_monitor
setDesignMode -process 45

# Derive the tree from the existing 10 MHz SDC clock; do not create a second clock.
create_ccopt_clock_tree_spec -file [file join $vc_out clock_tree.spec]
source [file join $vc_out clock_tree.spec]
set_ccopt_property buffer_cells {CLKBUFX2 CLKBUFX4 CLKBUFX6 CLKBUFX8 CLKBUFX12}
set_ccopt_property inverter_cells {CLKINVX2 CLKINVX4 CLKINVX6 CLKINVX8}
# Values are ns for the loaded library. Starting design targets, not guarantees.
set_ccopt_property target_max_trans 0.5
set_ccopt_property target_skew 0.2
ccopt_design
set_propagated_clock [all_clocks]
saveDesign [file join $vc_out voice_monitor_cts_raw.enc]

# Repair short data paths using the actual clock-tree delays at this corner.
optDesign -postCTS -hold
globalNetConnect VDD -type pgpin -pin VDD -inst *
globalNetConnect VSS -type pgpin -pin VSS -inst *
sroute -nets {VDD VSS} -connect {corePin floatingStripe} \
    -allowLayerChange 1 -allowJogging 1 \
    -layerChangeRange {Metal1 Metal6} -targetViaLayerRange {Metal1 Metal6}
saveDesign [file join $vc_out voice_monitor_cts.enc]
report_ccopt_clock_trees -file [file join $vc_out clock_trees.rpt]
report_ccopt_skew_groups -file [file join $vc_out clock_skew.rpt]
checkPlace > [file join $vc_out placement_check.rpt]
verifyConnectivity -nets {VDD VSS} -type special > [file join $vc_out power_connectivity.rpt]
verifyGeometry > [file join $vc_out geometry.rpt]
timeDesign -postCTS -outDir [file join $vc_out timing_setup]
timeDesign -postCTS -hold -outDir [file join $vc_out timing_hold]
puts "VOICE CTS STAGE FINISHED"
puts "REPORT DIRECTORY: $vc_out"
puts "Review actual skew, setup/hold, electrical limits, power connections and geometry."
puts "Detailed signal routing and multi-corner/signoff verification are still pending."
