# Launch in a NEW session: innovus -files ./innovus_export_gds.tcl
# Exports the existing routed voice_monitor, not the newer voice_monitor_soc.
proc vg_read_gds {path} {
    set f [open $path rb]
    set blob [read $f]
    close $f
    set total [string length $blob]
    set offset 0
    set names [dict create]
    set refs [dict create]
    set ended 0
    while {$offset < $total} {
        # Some writers pad the file with zero bytes after ENDLIB.
        if {$ended} {
            if {[string trim [string range $blob $offset end] "\x00"] ne ""} {
                error "Unexpected data after GDS ENDLIB: $path"
            }
            break
        }
        if {$offset+4 > $total} {error "Truncated GDS header: $path"}
        binary scan [string range $blob $offset [expr {$offset+3}]] c4 bytes
        set length [expr {(([lindex $bytes 0]&255)<<8) | ([lindex $bytes 1]&255)}]
        set type [expr {[lindex $bytes 2]&255}]
        if {$length<4 || $length%2 || $offset+$length>$total} {
            error "Invalid GDS record at offset $offset in $path"
        }
        if {$type==6 || $type==18} {
            set name [string trimright [string range $blob [expr {$offset+4}] [expr {$offset+$length-1}]] "\x00"]
            if {$name eq ""} {error "Empty GDS structure/reference name"}
            if {$type==6} {
                if {[dict exists $names $name]} {error "Duplicate GDS structure: $name"}
                dict set names $name 1
            } else {dict set refs $name 1}
        }
        if {$type==4} {set ended 1}
        incr offset $length
    }
    if {!$ended || [dict size $names]==0} {error "No complete GDS library in $path"}
    return [list $names $refs]
}
proc vg_require_clean {path} {
    set f [open $path r]
    set contents [read $f]
    close $f
    if {![regexp {Verification Complete\s*:\s*0\s+Viols} $contents]} {
        error "Export stopped: review non-clean check $path"
    }
}

set vg_project [file dirname [file normalize [info script]]]
set vg_map $::env(STREAMOUT_MAP)
set vg_cells $::env(GPDK045_GDS_FILE)
foreach path [list $vg_map $vg_cells] {
    if {![file readable $path]} {error "Missing or unreadable export input: $path"}
}
# Confirm that the inspected map still contains every signal/power metal layer.
set f [open $vg_map r]; set vg_map_text [read $f]; close $f
foreach metal {1 2 3 4 5 6 7 8 9} {
    foreach object {NET SPNET PIN} {
        set pattern [format {(?m)^Metal%d[ \t]+%s[ \t]+[0-9]+[ \t]+[0-9]+[ \t]*$} $metal $object]
        if {![regexp $pattern $vg_map_text]} {error "Map lacks Metal$metal $object"}
    }
}
set vg_checkpoint ""
set vg_latest -1
foreach candidate [glob -nocomplain [file join $vg_project innovus_runs routed_* voice_monitor_routed.enc.dat]] {
    # Use a final routed checkpoint with the exported DEF, never raw routing/CTS.
    if {[file isdirectory $candidate] &&
        [file readable [file join [file dirname $candidate] voice_monitor_routed.def]] &&
        [file mtime $candidate]>$vg_latest} {
        set vg_checkpoint $candidate
        set vg_latest [file mtime $candidate]
    }
}
if {$vg_checkpoint eq ""} {error "No final routed voice_monitor checkpoint and DEF found under $vg_project/innovus_runs"}
puts "VOICE GDS: restoring $vg_checkpoint"
restoreDesign $vg_checkpoint voice_monitor
if {[dbGet top.name] ne "voice_monitor"} {error "Unexpected restored design name"}

# Do not substitute another 45 nm library merely because the node matches.
# Require every placed master name to exist in the selected GSCL GDS.
set vg_used [dbGet -u top.insts.cell.name]
set vg_library [vg_read_gds $vg_cells]
set vg_library_names [lindex $vg_library 0]
set vg_missing {}
foreach master $vg_used {
    if {![dict exists $vg_library_names $master]} {lappend vg_missing $master}
}
if {[llength $vg_missing]} {error "Cell GDS does not match these placed masters: $vg_missing"}
set vg_stamp [clock format [clock seconds] -format %Y%m%d_%H%M%S]
set vg_out [file join $vg_project gds_exports baseline_${vg_stamp}_[pid]]
file mkdir $vg_out
puts "VOICE GDS OUTPUT: $vg_out"
verifyGeometry > [file join $vg_out geometry.rpt]
verifyConnectivity -nets {VDD VSS} -type special > [file join $vg_out power_connectivity.rpt]
verifyConnectivity -type all > [file join $vg_out connectivity_all.rpt]
foreach report {geometry.rpt power_connectivity.rpt connectivity_all.rpt} {
    vg_require_clean [file join $vg_out $report]
}
file copy $vg_map [file join $vg_out streamOut.map]
set vg_gds [file join $vg_out voice_monitor.gds]
streamOut $vg_gds -mapFile $vg_map -merge [list $vg_cells] \
    -libName VOICE_MONITOR -structureName voice_monitor -units 1000 -mode ALL
if {![file readable $vg_gds] || [file size $vg_gds]==0} {error "GDS writer did not create a nonempty file"}

# Check the actual exported stream: top present, all masters defined and every
# SREF/AREF resolves. This is a structural check, not transistor-level DRC/LVS.
set vg_export [vg_read_gds $vg_gds]
set vg_names [lindex $vg_export 0]
set vg_refs [lindex $vg_export 1]
if {![dict exists $vg_names voice_monitor]} {error "GDS top voice_monitor is missing"}
foreach master $vg_used {
    if {![dict exists $vg_names $master]} {error "Merged GDS master missing: $master"}
}
foreach reference [dict keys $vg_refs] {
    if {![dict exists $vg_names $reference]} {error "Undefined GDS reference: $reference"}
}
set f [open [file join $vg_out export_summary.txt] w]
puts $f "GDSII export and structural hierarchy checks completed."
puts $f "Top: voice_monitor (initial routed implementation, not voice_monitor_soc)"
puts $f "Checkpoint: $vg_checkpoint"
puts $f "Cell layouts: $vg_cells"
puts $f "Map: $vg_map"
puts $f "Output: $vg_gds"
puts $f "Bytes: [file size $vg_gds]"
puts $f "Placed master types: [llength $vg_used]"
puts $f "Defined structures: [dict size $vg_names]; referenced structures: [dict size $vg_refs]"
puts $f "Innovus geometry, power and full connectivity reports: zero violations."
puts $f "Foundry GDS DRC/LVS, LEF-to-GDS geometric equivalence and stream-in inspection remain unverified."
puts $f "Existing typical-corner timing/power assumptions still apply; export is not fabrication signoff."
close $f
puts "VOICE GDS EXPORT FINISHED"
puts "GDS FILE: $vg_gds"
puts "SUMMARY: [file join $vg_out export_summary.txt]"
