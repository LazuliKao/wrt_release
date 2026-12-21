# kenzok8 Honk

可选导入 `kenzok8/openwrt-honk` 的预编译核心及 LuCI 面板。上游提供 x86_64、aarch64 和 armv7 核心，其他架构不可用。

Honk 的 CO-RE eBPF 程序需要与运行内核匹配的 BTF。该 recipe 默认编译并安装 `kenzok8/vmlinux-btf` 提供的独立 BTF 包到 `/usr/lib/debug/boot/vmlinux`，不强制启用内核内置 BTF。该包在构建主机缺少 pahole 时尝试自行编译 dwarves。若目标本身启用了内置 BTF，Honk 会优先使用 `/sys/kernel/btf/vmlinux`；否则回退到外置文件。

外置 BTF 存放于根文件系统，不占启动内核分区，但会增加固件大小和构建时间。该包使用独立的 shadow kernel 生成 BTF，必须验证其与实际运行内核的源码、补丁及配置匹配；仅内核版本相同不足以保证兼容。部分需要内核自身 BTF 的功能不能由外置文件替代。

在设备配置中启用：

```ini
ADD_RECIPES=luci_app_honk_kenzok8
```

此 recipe 与现有 `luci_app_honk` 使用相同的核心包名，不能同时启用。如果设备或 recipe set 已启用旧版，还需加入：

```ini
DISABLE_RECIPES=luci_app_honk
```
