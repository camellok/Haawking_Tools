@{
    Chip = 'HX280025C_EDD'
    OpenOcdConfig = 'config/attach_only.cfg'
    # Exclusive upper bound. Confirm against the ELF/MAP being investigated.
    StackLow = 0x00000000
    StackHigh = 0x00001000
    MaxStackBytes = 1024
    RamRegions = @(
        @{ Name = 'ram_m0_m1'; Start = 0x00000000; End = 0x00001000 }
        @{ Name = 'ram_ls4_ls7'; Start = 0x00010000; End = 0x00018000 }
        @{ Name = 'ram_gs0'; Start = 0x00018000; End = 0x0001A000 }
    )
}
