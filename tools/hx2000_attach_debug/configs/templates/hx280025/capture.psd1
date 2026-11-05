@{
    SchemaVersion = 1
    TemplateId = 'hx280025_edd'
    Chip = 'HX280025C_EDD'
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
        OpenMask = 0x60; LinkTopBit = 28; LinkBias = 3; LinkStride = 0x20
        OtpLinkOffsets = @(0x0,0x8,0x10)
        ZsbReadOffsets = @(0x0,0x4,0x8,0xc,0x10,0x14,0x18,0x1c)
        ZsbConfigOffsets = @(0x0,0x4,0x8,0xc)
        ZsbPasswordOffsets = @(0x10,0x14,0x18,0x1c)
        Zones = @(
            @{ Name = 'Zone1'; Base = 0x39400; OtpBase = 0x7A0000; OtpSetupOffsets = @(0x20,0x28,0x18,0x1c,0x38,0x3c) }
            @{ Name = 'Zone2'; Base = 0x39450; OtpBase = 0x7A0400; OtpSetupOffsets = @(0x20,0x28,0x18,0x1c,0x38,0x3c) }
        )
    }
    # Chip-wide candidates from the supplied vendor linker MEMORY layout.
    # End is exclusive, addresses/lengths are bytes. Not a customer stack limit.
    RamRegions = @(
        @{ Name = 'ram_m0_m1'; Start = 0x00000000; End = 0x00001000 }
        @{ Name = 'ram_ls4_ls7'; Start = 0x00010000; End = 0x00018000 }
        @{ Name = 'ram_gs0'; Start = 0x00018000; End = 0x0001A000 }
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
