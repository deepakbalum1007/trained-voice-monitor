# Fresh session: innovus -files ./innovus_route.tcl
# Prototype routing only: typical corner, approximate RC, SI disabled.
# The clock uncertainty assumptions are not signoff-qualified.
set vr_project [file dirname [file normalize [info script]]]
set vr_checkpoint ""
set vr_latest -1
foreach candidate [glob -nocomplain [file join $vr_project innovus_runs cts_recovered_* voice_monitor_cts_recovered.enc.dat]] {
    if {[file isdirectory $candidate] && [file mtime $candidate] > $vr_latest} {
        set vr_latest [file mtime $candidate]
        set vr_checkpoint $candidate
    }
}
if {$vr_checkpoint eq ""} {error "No recovered CTS checkpoint found. Send this message; do not use the 95%-density checkpoint."}
set vr_previous [file dirname $vr_checkpoint]
# Check the actual saved reports before advancing; do not infer cleanliness
# from a successful script return or from timing alone.
foreach report {power_connectivity.rpt geometry.rpt} {
    set report_path [file join $vr_previous $report]
    if {![file readable $report_path]} {error "Missing pre-routing check: $report_path"}
    set channel [open $report_path r]
    set contents [read $channel]
    close $channel
    if {![regexp {Verification Complete\s*:\s*0\s+Viols} $contents]} {
        error "Pre-routing check is not clean: $report_path. Send that report before routing."
    }
}
set vr_stamp [clock format [clock seconds] -format %Y%m%d_%H%M%S]
set vr_out [file join $vr_project innovus_runs routed_${vr_stamp}_[pid]]
file mkdir $vr_out
puts "VOICE ROUTING: restoring $vr_checkpoint"
puts "VOICE ROUTING OUTPUT: $vr_out"
restoreDesign $vr_checkpoint voice_monitor
setDesignMode -process 45
set_interactive_constraint_modes {VOICE_FUNC}
set_propagated_clock [all_clocks]
# Preserve the declared prototype budgets from the accepted recovery run.
set_clock_uncertainty -setup 1.0 [all_clocks]
set_clock_uncertainty -hold 0.1 [all_clocks]
setNanoRouteMode -routeWithTimingDriven true
setNanoRouteMode -routeWithSiDriven false
routeDesign
saveDesign [file join $vr_out voice_monitor_routed_raw.enc]

# Timing and electrical repair after actual routing; leave limits unchanged.
optDesign -postRoute -setup -hold
optDesign -postRoute -drv
globalNetConnect VDD -type pgpin -pin VDD -inst *
globalNetConnect VSS -type pgpin -pin VSS -inst *
sroute -nets {VDD VSS} -connect {corePin floatingStripe} \
    -allowLayerChange 1 -allowJogging 1 \
    -layerChangeRange {Metal1 Metal6} -targetViaLayerRange {Metal1 Metal6}
ecoRoute
saveDesign [file join $vr_out voice_monitor_routed.enc]
checkPlace > [file join $vr_out placement_check.rpt]
verifyConnectivity -nets {VDD VSS} -type special > [file join $vr_out power_connectivity.rpt]
verifyConnectivity -type all > [file join $vr_out connectivity_all.rpt]
verifyGeometry > [file join $vr_out geometry.rpt]
timeDesign -postRoute -outDir [file join $vr_out timing_setup]
timeDesign -postRoute -hold -outDir [file join $vr_out timing_hold]
saveNetlist -excludeLeafCell [file join $vr_out voice_monitor_routed.v]
defOut [file join $vr_out voice_monitor_routed.def]
puts "VOICE ROUTING STAGE FINISHED"
puts "REPORT DIRECTORY: $vr_out"
puts "Review final setup/hold, electrical rules, geometry and connectivity."
puts "No GDSII export or manufacturing signoff is claimed by this script."
