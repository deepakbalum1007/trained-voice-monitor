# Run in a FRESH session: innovus -files ./innovus_place_v2.tcl
# Restores the saved floorplan, preserving it, and writes a new stage directory.
# Prototype power-grid dimensions are starting values, not IR/EM signoff.
set vp_project [file dirname [file normalize [info script]]]
set vp_lef $::env(GPDK045_LIB_DIR)/gsclib045.lef
set vp_checkpoint ""
set vp_latest -1
foreach candidate [glob -nocomplain [file join $vp_project innovus_runs floorplan_* *.enc.dat]] {
    if {[file isdirectory $candidate] && [file mtime $candidate] > $vp_latest} {
        set vp_latest [file mtime $candidate]
        set vp_checkpoint $candidate
    }
}
if {$vp_checkpoint eq ""} {
    set vp_existing [glob -nocomplain [file join $vp_project innovus_runs floorplan_* *]]
    error "Saved floorplan directory not found. Available files/directories: {$vp_existing}. Send this entire error; no manual edits are needed."
}
if {![file readable $vp_lef]} {error "Cannot read $vp_lef"}

# Read actual routing-layer names/directions from LEF (not pin LAYER references).
set vp_file [open $vp_lef r]
set vp_text [read $vp_file]
close $vp_file
set vp_layer ""
set vp_type ""
set vp_direction ""
set vp_horizontal {}
set vp_vertical {}
set vp_bottom ""
foreach vp_line [split $vp_text \n] {
    set vp_line [lindex [split $vp_line #] 0]
    if {[regexp {^\s*LAYER\s+(\S+)\s*$} $vp_line match name]} {
        set vp_layer $name
        set vp_type ""
        set vp_direction ""
    }
    if {[regexp {^\s*TYPE\s+(\S+)\s*;} $vp_line match kind]} {set vp_type $kind}
    if {[regexp {^\s*DIRECTION\s+(HORIZONTAL|VERTICAL)\s*;} $vp_line match direction]} {set vp_direction $direction}
    if {[regexp {^\s*END\s+(\S+)} $vp_line match ended] && $vp_layer ne "" && $ended eq $vp_layer} {
        if {$vp_type eq "ROUTING"} {
            if {$vp_bottom eq ""} {set vp_bottom $vp_layer}
            if {$vp_direction eq "HORIZONTAL"} {lappend vp_horizontal $vp_layer}
            if {$vp_direction eq "VERTICAL"} {lappend vp_vertical $vp_layer}
        }
        set vp_layer ""
    }
}
if {[llength $vp_horizontal] < 3 || [llength $vp_vertical] < 3} {
    error "Cannot identify sufficient routing layers from the LEF. Send this error for adjustment."
}
set vp_h [lindex $vp_horizontal 2]
set vp_v [lindex $vp_vertical 2]
set vp_stamp [clock format [clock seconds] -format %Y%m%d_%H%M%S]
set vp_out [file join $vp_project innovus_runs placed_${vp_stamp}_[pid]]
file mkdir $vp_out
puts "VOICE PLACEMENT: restoring $vp_checkpoint"
puts "VOICE POWER GRID: horizontal=$vp_h vertical=$vp_v bottom=$vp_bottom"
puts "VOICE PLACEMENT OUTPUT: $vp_out"

restoreDesign $vp_checkpoint voice_monitor
# The earlier import left the process unspecified. Explicitly select 45 nm.
setDesignMode -process 45
globalNetConnect VDD -type pgpin -pin VDD -inst *
globalNetConnect VSS -type pgpin -pin VSS -inst *

# Place signal pins around the block and build an initial supply ring/stripes.
assignIoPins
addRing -nets {VDD VSS} -type core_rings -follow core \
    -layer [list top $vp_h bottom $vp_h left $vp_v right $vp_v] \
    -width 2 -spacing 1 -offset 1
addStripe -nets {VDD VSS} -layer $vp_v -direction vertical \
    -width 2 -spacing 1 -set_to_set_distance 40 -start_offset 10

placeDesign
# Connect placed standard-cell supply pins and follow-pin rails to the grid.
sroute -nets {VDD VSS} -connect {corePin floatingStripe} \
    -allowLayerChange 1 -allowJogging 1 \
    -layerChangeRange [list $vp_bottom $vp_v] \
    -targetViaLayerRange [list $vp_bottom $vp_v]

# Preserve a checkpoint before timing/report generation in case a report fails.
saveDesign [file join $vp_out voice_monitor_placed.enc]
checkPlace > [file join $vp_out placement_check.rpt]
verifyConnectivity -type special > [file join $vp_out power_connectivity.rpt]
verifyGeometry > [file join $vp_out geometry.rpt]
timeDesign -preCTS -outDir [file join $vp_out timing]
puts "VOICE PLACEMENT STAGE FINISHED"
puts "Reports and checkpoint: $vp_out"
puts "Review placement, power connectivity and geometry reports before advancing."
puts "Signal routing and the clock tree are not built yet. RC remains approximate."
