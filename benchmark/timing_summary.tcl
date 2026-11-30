# One post-fit setup corner, one clock summary. No detailed path listing.
project_open -revision bench bench
create_timing_netlist -model slow
set_operating_conditions -model slow -temperature 85 -voltage 1200
read_sdc
update_timing_netlist
report_clock_fmax_summary -file bench.safe-fmax.rpt
create_timing_summary -setup -file bench.safe-setup.rpt
delete_timing_netlist
project_close
