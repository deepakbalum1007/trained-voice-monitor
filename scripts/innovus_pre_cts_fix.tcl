# Run in a fresh Innovus session:
# innovus -files ./innovus_pre_cts_fix.tcl
# Repair electrical design rules and explicitly check power nets before CTS.
set vf_project [file dirname [file normalize [info script]]]
set vf_checkpoint ""
set vf_latest -1
foreach candidate [glob -nocomplain [file join $vf_project innovus_runs placed_* *.enc.dat]] {
    if {[file isdirectory $candidate] && [file mtime $candidate] > $vf_latest} {
        set vf_latest [file mtime $candidate]
        set vf_checkpoint $candidate
    }
}
if {$vf_checkpoint eq ""} {error "No placed checkpoint directory found under $vf_project/innovus_runs"}
set vf_stamp [clock format [clock seconds] -format %Y%m%d_%H%M%S]
set vf_out [file join $vf_project innovus_runs prects_fix_${vf_stamp}_[pid]]
file mkdir $vf_out
puts "VOICE PRE-CTS REPAIR: restoring $vf_checkpoint"
puts "VOICE PRE-CTS OUTPUT: $vf_out"
restoreDesign $vf_checkpoint voice_monitor
setDesignMode -process 45

# Use the timing engine's DRV repair (buffering/resizing); do not relax limits.
# Completion does not guarantee all violations are fixed: review final reports.
optDesign -preCTS -drv
globalNetConnect VDD -type pgpin -pin VDD -inst *
globalNetConnect VSS -type pgpin -pin VSS -inst *
# Reconnect supply pins of any newly inserted cells to the existing power grid.
sroute -nets {VDD VSS} -connect {corePin floatingStripe} \
    -allowLayerChange 1 -allowJogging 1 \
    -layerChangeRange {Metal1 Metal6} -targetViaLayerRange {Metal1 Metal6}
saveDesign [file join $vf_out voice_monitor_prects.enc]
checkPlace > [file join $vf_out placement_check.rpt]
# Net names must be explicit: -type special alone included unrouted signals
# in this installed release. Keep all checks for unconnected supply pins.
verifyConnectivity -nets {VDD VSS} -type special > [file join $vf_out power_connectivity.rpt]
verifyGeometry > [file join $vf_out geometry.rpt]
timeDesign -preCTS -outDir [file join $vf_out timing]
puts "VOICE PRE-CTS CHECKS FINISHED"
puts "REPORT DIRECTORY: $vf_out"
puts "Review remaining electrical violations, supply connectivity and geometry before CTS."
