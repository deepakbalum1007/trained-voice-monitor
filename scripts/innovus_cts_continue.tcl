# Source ONLY in the still-open session stopped just after ccopt_design.
# This continues without restoring or repeating CTS.
if {![info exists vc_out] || ![file isdirectory $vc_out]} {
    error "The CTS session variables are missing. This continuation requires the same open Innovus session that stopped at set_propagated_clock."
}
set_interactive_constraint_modes {VOICE_FUNC}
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
