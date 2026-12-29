# Source in the SAME session stopped at post-route optDesign (IMPOPT-6080).
# Does not restore a database or repeat the initial routeDesign.
if {![info exists vr_out] || ![file isdirectory $vr_out]} {
    error "Routing session variables are unavailable. This continuation requires the same open Innovus session."
}
setAnalysisMode -analysisType onChipVariation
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
