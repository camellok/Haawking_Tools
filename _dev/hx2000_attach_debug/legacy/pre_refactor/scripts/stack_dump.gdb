# Bounds supplied by collect_context.ps1 from the chip-local data file.
set $attach_sp = (unsigned long)$sp
if (($attach_sp >= $attach_stack_low) && ($attach_sp < $attach_stack_high) && (($attach_sp & 3) == 0))
    set $attach_dump_end = $attach_sp + $attach_max_stack_bytes
    if $attach_dump_end > $attach_stack_high
        set $attach_dump_end = $attach_stack_high
    end
    echo \n===== BOUNDED STACK DUMP =====\n
    eval "x/%dwx 0x%x", ($attach_dump_end - $attach_sp) / 4, $attach_sp
    dump binary memory stack_dump.bin $attach_sp $attach_dump_end
else
    echo \nSTACK SKIPPED: SP outside confirmed bounds or unaligned.\n
end
