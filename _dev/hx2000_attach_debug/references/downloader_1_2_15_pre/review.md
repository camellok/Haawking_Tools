# Downloader 配置参考

来源为 D:\haawking_downloader_1.2.15.pre\openocd\profile\HXS320F280025C\EDD\config，于 2026-11-13 复制两个 cfg，均校验 SHA256 与来源一致。

两配置仅 transport select jtag/cjtag 不同。无 source 引用，无显式密码或 unlock 命令，无直接 DMCONTROL 操作。

可见顺序为适配器及 TAP/target 定义、SRAM 工作区配置、SBA 优先、scan_chain、Flash bank 注册、init、halt。reset_config trst_only 是复位线策略配置，文件中没有显式 reset 命令，仍需另查 init 与厂商驱动的内部行为。

SRAM 工作区为 0x10000 起 8192 字节，work-area-backup=0。配置声明本身不能证明已写 SRAM，后续调用下载算法时需核对工作区使用。采集上下文时不能直接沿用整个下载流程。

现有 attach 模板也已启用 riscv set_prefer_sba on，因此此项没有构成新的差异。此配置没有展现解锁与 DM 激活的内部先后顺序，仍需要配套 OpenOCD 实现或上层调用证据。

本次仅复制和静态检查配置，未执行下载配置。
