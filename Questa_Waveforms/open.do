set tracePath [tk_getOpenFile -title "Choose a simulation waveform" -initialdir [pwd] -filetypes {{{Questa waveforms} {.wlf}}}]
if {$tracePath ne ""} {
    set traceName [file rootname [file tail $tracePath]]
    dataset open $tracePath $traceName
    view wave
    add wave -radix hexadecimal -r ${traceName}:/*
    wave zoom full
}
