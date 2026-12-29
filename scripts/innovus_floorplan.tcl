# Run in the configured Cadence lab terminal:
# innovus -files innovus_floorplan.tcl
# First physical-design stage only: import and floorplan, no placement/routing.
set voice_project [file dirname [file normalize [info script]]]
set voice_lib $::env(GPDK045_LIB_DIR)
set voice_lef [file join $voice_lib gsclib045.lef]
set voice_typ [file join $voice_lib timing typical.lib]

# Select the newest physical-library synthesis with both exported results.
# Older logical-only synthesis outputs are deliberately excluded.
set voice_netlist ""
set voice_newest -1
foreach candidate [glob -nocomplain [file join $voice_project synthesis_runs physical_* results voice_monitor_mapped.v]] {
    set candidate_sdc [file join [file dirname $candidate] voice_monitor_mapped.sdc]
    if {[file readable $candidate] && [file readable $candidate_sdc]} {
        set candidate_time [file mtime $candidate]
        if {$candidate_time > $voice_newest} {
            set voice_newest $candidate_time
            set voice_netlist $candidate
            set voice_sdc $candidate_sdc
        }
    }
}
if {$voice_netlist eq ""} {
    error "No physical-library mapped netlist and SDC found under $voice_project/synthesis_runs. Send this message; do not rerun synthesis yet."
}
foreach needed [list $voice_netlist $voice_sdc $voice_lef $voice_typ] {
    if {![file readable $needed]} {error "Missing required input: $needed"}
}

# Discover power and ground pin names from the actual LEF rather than guessing.
set voice_f [open $voice_lef r]
set voice_lef_text [read $voice_f]
close $voice_f
set voice_power_pins {}
set voice_ground_pins {}
set voice_pin ""
foreach line [split $voice_lef_text \n] {
    set line [lindex [split $line #] 0]
    if {[regexp {^\s*PIN\s+(\S+)} $line match pin]} {
        set voice_pin [string trim $pin \" ]
    }
    if {$voice_pin ne "" && [regexp {^\s*USE\s+POWER\s*;} $line]} {
        lappend voice_power_pins $voice_pin
    }
    if {$voice_pin ne "" && [regexp {^\s*USE\s+GROUND\s*;} $line]} {
        lappend voice_ground_pins $voice_pin
    }
    if {[regexp {^\s*END\s+(\S+)} $line match ended] && $ended eq $voice_pin} {
        set voice_pin ""
    }
}
set voice_power_pins [lsort -unique $voice_power_pins]
set voice_ground_pins [lsort -unique $voice_ground_pins]
if {[llength $voice_power_pins] != 1 || [llength $voice_ground_pins] != 1} {
    error "Expected one standard-cell power and ground pin name. LEF has power={$voice_power_pins}, ground={$voice_ground_pins}. Send this message for setup adjustment."
}
set voice_power_net [lindex $voice_power_pins 0]
set voice_ground_net [lindex $voice_ground_pins 0]

set voice_stamp [clock format [clock seconds] -format %Y%m%d_%H%M%S]
set voice_out [file join $voice_project innovus_runs floorplan_${voice_stamp}_[pid]]
file mkdir $voice_out
set voice_mmmc [file join $voice_out mmmc.tcl]
set voice_f [open $voice_mmmc w]
puts $voice_f "# Typical-corner bring-up only, not multi-corner signoff."
puts $voice_f [list create_library_set -name VOICE_TYP_LIB -timing [list $voice_typ]]
puts $voice_f [list create_rc_corner -name VOICE_INITIAL_RC -T 25]
puts $voice_f [list create_delay_corner -name VOICE_TYP_DELAY -library_set VOICE_TYP_LIB -rc_corner VOICE_INITIAL_RC]
puts $voice_f [list create_constraint_mode -name VOICE_FUNC -sdc_files [list $voice_sdc]]
puts $voice_f [list create_analysis_view -name VOICE_TYP_VIEW -constraint_mode VOICE_FUNC -delay_corner VOICE_TYP_DELAY]
puts $voice_f [list set_analysis_view -setup [list VOICE_TYP_VIEW] -hold [list VOICE_TYP_VIEW]]
close $voice_f

puts "VOICE IMPORT: $voice_netlist"
puts "VOICE SUPPLIES: power=$voice_power_net ground=$voice_ground_net"
puts "VOICE OUTPUT: $voice_out"
set init_design_netlisttype Verilog
set init_top_cell voice_monitor
set init_verilog $voice_netlist
set init_lef_file [list $voice_lef]
set init_mmmc_file $voice_mmmc
set init_pwr_net [list $voice_power_net]
set init_gnd_net [list $voice_ground_net]
init_design
globalNetConnect $voice_power_net -type pgpin -pin $voice_power_net -inst *
globalNetConnect $voice_ground_net -type pgpin -pin $voice_ground_net -inst *

# Square core, 55% initial cell utilization, 10 um margins on each side.
# This reserves space for placement and wires. This is not final die sizing.
floorPlan -r 1.0 0.55 10 10 10 10
checkDesign -netlist > [file join $voice_out import_check.rpt]
saveDesign [file join $voice_out voice_monitor_floorplan.enc]
puts "VOICE FLOORPLAN FINISHED"
puts "Checkpoint: [file join $voice_out voice_monitor_floorplan.enc]"
puts "This stage has not placed cells, built the power grid/clock tree, or routed wires."
