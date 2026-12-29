# Run with: genus -legacy_ui -files synth.tcl
# Gate synthesis only: this first run does not require technology/cell LEF.
set script_dir [file dirname [file normalize [info script]]]
lcd $script_dir
set top voice_monitor
set library_dir $::env(GPDK045_LIB_DIR)
if {[info exists ::env(VOICE_LIB_DIR)]} {
    set library_dir [file normalize $::env(VOICE_LIB_DIR)]
}
set corner typical
if {[info exists ::env(VOICE_SYNTH_CORNER)]} {
    set corner $::env(VOICE_SYNTH_CORNER)
}
if {$corner ni {typical slow fast}} {
    error "VOICE_SYNTH_CORNER must be typical, slow or fast"
}
set liberty [file join $library_dir timing ${corner}.lib]
foreach required [list $liberty constraints.sdc gru_core.v average_alert.v voice_monitor.v activation_luts.vh] {
    if {![file readable $required]} {
        error "Missing or unreadable required file: $required"
    }
}

# Every run gets a new directory; previous netlists and reports are preserved.
set stamp [clock format [clock seconds] -format %Y%m%d_%H%M%S]
set run_dir [file join $script_dir synthesis_runs ${corner}_${stamp}_[pid]]
set report_dir [file join $run_dir reports]
set result_dir [file join $run_dir results]
file mkdir $report_dir $result_dir

puts "VOICE SYNTHESIS: top=$top, library=$liberty"
puts "VOICE SYNTHESIS: current prototype, 10 MHz block-level constraints"
puts "VOICE SYNTHESIS: output directory=$run_dir"

set_attribute lib_search_path [list [file join $library_dir timing]] /
set_attribute hdl_search_path [list $script_dir] /
set_attribute library [list $liberty] /
set_attribute syn_generic_effort medium /
set_attribute syn_map_effort medium /
set_attribute syn_opt_effort medium /

# Read synthesizable modules only. Testbenches and HEX files are not RTL inputs.
read_hdl [list gru_core.v average_alert.v voice_monitor.v]
elaborate $top
check_design -unresolved > [file join $report_dir unresolved.rpt]
read_sdc constraints.sdc

syn_generic
report area > [file join $report_dir generic_area.rpt]
syn_map
syn_opt

report area > [file join $report_dir area.rpt]
report gates > [file join $report_dir gates.rpt]
report timing > [file join $report_dir timing.rpt]
check_design -unresolved > [file join $report_dir unresolved_after_mapping.rpt]
write_hdl > [file join $result_dir voice_monitor_mapped.v]
write_sdc > [file join $result_dir voice_monitor_mapped.sdc]

# Vectorless power is a diagnostic, not the hackathon's workload power result.
# Allow the basic netlist/timing deliverables to remain usable if this command
# is unavailable with the installed license/version.
if {[catch {report power > [file join $report_dir power_vectorless.rpt]} power_error]} {
    puts "NOTE: optional vectorless power report unavailable: $power_error"
}

puts "VOICE SYNTHESIS SCRIPT FINISHED"
puts "Review these reports for errors and timing violations before accepting the run:"
puts "  [file join $report_dir unresolved_after_mapping.rpt]"
puts "  [file join $report_dir area.rpt]"
puts "  [file join $report_dir timing.rpt]"
puts "Mapped netlist: [file join $result_dir voice_monitor_mapped.v]"
puts "Leave Genus open for inspection; type quit when finished."
