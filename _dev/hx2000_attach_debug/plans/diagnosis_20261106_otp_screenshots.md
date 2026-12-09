# 用户 OTP 截图解析（仅安全配置字段）

仅使用用户截图中的非密码字段；不复制截图、不转录密码行、不生成密码摘要。没有连接硬件或修改任何正式代码/工程/OTP。

## 字节顺序及有效块

截图 Memory 视图按递增地址分组显示字节，需还原为小端32位。例如FA A9 FF FF对应0xFFFFA9FA，不能直接当作0xFAA9FFFF。

Zone1三个物理LinkPointer均为0x1FFFFFF0，最高有效零位为bit3，SDK计算ZSB=0x7A0000+(3+3)*0x20=0x7A00C0。Zone2三个指针均0x1FFFFFFF，选择默认ZSB=0x7A0440。29位掩码为SDK定义0x1FFFFFFF；与此前调试shadow显示的高保留位不同不代表指针改变。

## 有效ZSB配置

ZSB前16字节顺序是EXEONLYRAM、EXEONLYSECT、GRABRAM、GRABSECT；不是影子寄存器的排列顺序。

| 字段 | Zone1地址/值 | Zone2地址/值 |
| --- | --- | --- |
| EXEONLYRAM | 0x7A00C0 / 0xFFFFFFFF | 0x7A0440 / 0xFFFFFFFF |
| EXEONLYSECT | 0x7A00C4 / 0xFFFFFFEF | 0x7A0444 / 0xFFFFFFFF |
| GRABRAM | 0x7A00C8 / 0xFFFFA9FA | 0x7A0448 / 0xFFFFAAFF |
| GRABSECT | 0x7A00CC / 0xAAAAA5AA | 0x7A044C / 0xAAAAAAAA |

SDK确认LS4枚举4，EXEONLYRAM对应bit4，状态0=Protected、1=Unprotected；Flash EXEONLY位号对应sector枚举。GRAB每模块/sector占2位。按有效字段计算：

- LS4：Z1字段01、Z2字段10，Zone1归属；Z1 EXEONLYRAM bit4=1，无EXEONLY。
- LS5/LS6/LS7：两区字段均10，无zone归属，RAM EXEONLY亦未设置。
- Sector4：Z1字段01、Z2字段10，Zone1归属；EXEONLYSECT bit4=0，设置EXEONLY。
- Sector5：Z1字段01、Z2字段10，Zone1归属；EXEONLYSECT bit5=1，无EXEONLY。
- 其余0..15 Flash sector：两区字段均10，无zone归属。

这些结论与此前影子寄存器Z1 GRABSECT=AAAAA5AA、EXEONLYSECT=0000FFEF、EXEONLYRAM=000000F0，以及RAMSTAT/SECTSTAT有效字段相容。GRABRAM OTP保留位不应简单与影子寄存器整字比较。

## 与LED工程关系

HX280025_GPIO_toggle的Debug makefile明确使用FLASH linker及__RUNNING_IN_FLASH_。map确认.data位于0x10000、SysCtl_delay=0x10010、Flash_initModule=0x10038，均在Zone1 LS4；_init会复制.data与ramfunc，main的Device_init会调用Flash_initModule。程序中的数据读取需要满足安全域访问条件，因此“非Zone1 Flash代码访问Zone1 LS4”的可能性仍应查证。

撤回/更新此前用户口述LS4为EXEONLY的假设：当前有效OTP显示EXEONLY在Sector4，而非LS4；不能再将LS4数据读取问题归因于LS4 EXEONLY。Flash sector具体地址几何尚未在本轮核定，不把代码起点0x600000和整个text段的sector归属作为已核定事实。

下一项可控对照是保持OTP不变，仅在隔离工程中将.data/ramfunc/.bss运行地址移到已确认无zone归属的LS5及后续可用RAM，再由用户烧录检查脱机LED；该变更尚未实施或获得明确范围确认。正式capture继续冻结。
