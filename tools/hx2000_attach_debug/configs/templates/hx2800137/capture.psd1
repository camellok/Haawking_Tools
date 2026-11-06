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
    # Password layout from vendor dcsm.c/h; host latch sequence from OpenOCD
    # 2.5.32 hxs320f2800137_edb_unlock. Addresses are bytes.
    Security = @{
        OpenMask = 0x600000; LinkTopBit = 13; LinkBias = 2; LinkStride = 0x40
        OtpLinkOffsets = @(0x0,0x4,0x8)
        # This device's CSMPSWD0..3 are at ZSB+0x00..0x0c, not +0x10.
        ZsbReadOffsets = @(0x0,0x4,0x8,0xc,0x10,0x14,0x18,0x1c,0x28,0x2c,0x30,0x38,0x3c)
        ZsbPasswordOffsets = @(0x0,0x4,0x8,0xc)
        ReloadOtpLinkPointersBeforePassword = $true
        Zones = @(
            @{ Name = 'Zone1'; Base = 0x219400; OtpBase = 0x640000; OtpSetupOffsets = @(0xc,0x10,0x14,0x18,0x1c,0x20,0x24,0x28,0x2c)
               ZsbConfigOffsets = @(0x10,0x14,0x18,0x1c,0x28,0x2c,0x30,0x38,0x3c) }
            @{ Name = 'Zone2'; Base = 0x219480; OtpBase = 0x640400; OtpSetupOffsets = @(0x10,0x14,0x18,0x1c,0x20,0x24)
               ZsbConfigOffsets = @(0x10,0x14,0x18,0x1c,0x28,0x2c,0x30) }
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
