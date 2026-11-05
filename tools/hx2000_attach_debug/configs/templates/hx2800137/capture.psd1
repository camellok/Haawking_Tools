@{
    SchemaVersion = 1
    TemplateId = 'hx2800137_ede'
    Chip = 'HX2800137_EDE'
    Xlen = 32
    ByteOrder = 'little'
    OpenOcdConfig = 'attach.cfg'
    AdapterDriver = 'cmsis-dap'
    DefaultTransport = 'jtag'
    CandidateTransports = @('jtag', 'cjtag')
    DefaultSpeedKHz = 1000
    VerificationStatus = 'ConfigParsedOnly_NoHardware'
    TargetName = 'riscv.cpu'
    SupportedOpenOcdVersions = @('2.5.32')
    SupportedGdbMajorVersions = @(12)
    ExitHaltVerified = $false
    PcRegister = 'pc'
    GprCount = 32
    # Vendor dcsm.c DCSM_unlockZone1/2CSM; addresses are bytes.
    Security = @{
        OpenMask = 0x600000; LinkTopBit = 13; LinkBias = 2; LinkStride = 0x40
        Zones = @(
            @{ Name = 'Zone1'; Base = 0x219400; OtpBase = 0x640000 }
            @{ Name = 'Zone2'; Base = 0x219480; OtpBase = 0x640400 }
        )
    }
    # Chip-wide candidates from the supplied vendor linker MEMORY layout.
    # End is exclusive, addresses/lengths are bytes. Not a customer stack limit.
    RamRegions = @(
        @{ Name = 'ram_stack'; Start = 0x00000000; End = 0x00000800 }
        @{ Name = 'ram_m0'; Start = 0x00000800; End = 0x00004000 }
        @{ Name = 'ram_ls0'; Start = 0x00010000; End = 0x00014000 }
    )
    Csrs = @(
        @{ Name = 'mstatus'; Number = 0x300 }
        @{ Name = 'mie'; Number = 0x304 }
        @{ Name = 'mtvec'; Number = 0x305 }
        @{ Name = 'mepc'; Number = 0x341 }
        @{ Name = 'mcause'; Number = 0x342 }
        @{ Name = 'mtval'; Number = 0x343 }
        @{ Name = 'mip'; Number = 0x344 }
    )
}
