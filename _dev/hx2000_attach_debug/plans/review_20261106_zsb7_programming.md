# HX280025 LED 工程：Zone1 ZSB7 烧录前检查

## 最终方案

用户原要求ZSB6、全Flash普通安全保护、RAM不保护、密码不变。核对用户OTP截图后，ZSB6的出厂密码第2字掩码0x8DFFFFFF与当前密码存在0到1冲突，不能满足“密码不变”。用户明确选择ZSB7，保持密码不变。ZSB7对应出厂掩码0x53FFFFFF，兼容性检查通过；报告不包含密码数值或密码摘要。

项目：tools/hx2000_attach_debug/demos/HX280025_GPIO_toggle。

- 仅Zone1由ZSB5推进到ZSB7，跳过ZSB6，不写ZSB6或旧ZSB5。
- Bank0主Flash 0x00600000～0x0063FFFF（256 KiB、Sector0～15）全部属于Zone1。
- EXEONLY关闭；本次为普通Zone1安全保护。
- LS4～LS7均不属于任一区，保持非安全RAM。
- Zone2继续使用既有ZSB1，无需迁移；本次镜像不输出Zone2 OTP数据。
- 两个汇编文件中的密码字与本地cfg逐字一致，未编辑密码数据。Zone2原参考内容整体#if 0保留。

## 本次镜像应有的 OTP 内容

| 地址 | 值/内容 |
| --- | --- |
| 0x007A0000 | 0x1FFFFFC0，LinkPointer1 |
| 0x007A0004 | 0xFFFFFFFF，保留字 |
| 0x007A0008 | 0x1FFFFFC0，LinkPointer2 |
| 0x007A000C | 0xFFFFFFFF，保留字 |
| 0x007A0010 | 0x1FFFFFC0，LinkPointer3 |
| 0x007A0014 | 0xFFFFFFFF，保留字 |
| 0x007A0100 | 0xFFFFFFFF，EXEONLYRAM |
| 0x007A0104 | 0xFFFFFFFF，EXEONLYSECT |
| 0x007A0108 | 0xFFFFAAFF，GRABRAM |
| 0x007A010C | 0x55555555，GRABSECT |
| 0x007A0110～0x007A011F | 当前Zone1密码，内容不在报告中展示 |

链接输出共56字节OTP：24字节LinkPointer区域（包括三个全1保留字）及32字节ZSB7。没有Boot、PSWDLOCK、CRCLOCK、JTAGLOCK、Zone2或其他ZSB的输出。固定头部的全1保留字与用户截图一致。

## LinkPointer 与 OTP 兼容性

现有三份物理Zone1 LinkPointer为0x1FFFFFF0。目标0x1FFFFFC0只额外清除bit4、bit5，不需要0到1。目标最高有效零位bit5，SDK选址公式：0x007A0000+(5+3)*0x20=0x007A0100，即ZSB7。

依据用户截图，目标ZSB7的配置字和密码其他字为全1、密码第2字出厂值0x53FFFFFF。逐字检查(old & desired)==desired已通过，包括密码字；未以错误的ZSB6出厂掩码代替ZSB7。Zone2无需任何OTP变化。

检查依据是用户提供的这颗板子的OTP截图及当前本地cfg；本轮未重新连接硬件、未另读OTP、未执行烧录。若烧录对象换成另一颗芯片，截图中的目标槽状态不能替代那颗芯片的实际OTP内容。

## 已修改文件

- src/hx28002x_dcsm_z1otp.S：三份指针改为0x1FFFFFC0，更新ZSB7说明，其余配置/密码字保持原值。
- src/hx28002x_dcsm_z2otp.S：本次整体禁用OTP发射，保留原参考数据。
- haawking-drivers/ldscripts/28002x_DCSM.ld：Zone1输出地址改为0x007A0100，添加地址、长度及禁止其他OTP输出的链接断言。

原有Flash linker已包含28002x_DCSM.ld，无需修改.cproject、.project、.haawking或.launch。

## 实际构建和验证

构建方式：IDE 2.3.17原生Java/CDT headless，导入原工程，以原Debug配置cleanBuild，未复用旧OTP对象，也未手工拼接最终镜像。生成的src/subdir.mk确实包含两份新增.S文件。

验证结果在_dev/hx2000_attach_debug/artifacts/20261106_zsb7/build_001/verification.json：

- 原厂构建退出0；项目和IDE启动元数据逐字未变。
- ELF32 little-endian RISC-V，程序入口0x00600000。
- ELF中的两个非空OTP段：.dcsm_otp_z1_linkpointer地址0x7A0000/长度24；.dcsm_zsel_z1地址0x7A0100/长度32。
- ELF逐字核对指针、配置及保留不变的密码，通过。
- Intel HEX逐条检查长度和校验和，通过；所有OTP字节与已验证ELF一致。
- HEX地址仅落在主Flash和上述56字节OTP，未夹带RAM写入或其他OTP区域。
- ZSB7密码与当前cfg一致，出厂0位兼容性通过；报告和构建日志不输出密码。

当前生成的候选：

- tools/hx2000_attach_debug/demos/HX280025_GPIO_toggle/Debug/HX280025_GPIO_toggle.elf
- tools/hx2000_attach_debug/demos/HX280025_GPIO_toggle/Debug/HX280025_GPIO_toggle.hex

本轮没有访问板子、烧录、复位、运行或修改capture；代码和候选仍仅在本地，未提交或推送。
