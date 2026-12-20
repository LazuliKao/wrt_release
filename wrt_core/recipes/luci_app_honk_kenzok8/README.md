# kenzok8 Honk

可选导入 `kenzok8/openwrt-honk` 的预编译核心及 LuCI 面板。上游提供 x86_64、aarch64 和 armv7 核心，其他架构不可用。

Honk 的 CO-RE eBPF 程序需要与运行内核匹配的 BTF。该 recipe 启用内核内置 BTF，供 `/sys/kernel/btf/vmlinux` 使用；OpenWrt 会通过 `CONFIG_KERNEL_DEBUG_INFO_BTF` 自动选择构建主机工具 dwarves（pahole）。启用后内核需要重新编译，固件大小也会增加。

在设备配置中启用：

```ini
ADD_RECIPES=luci_app_honk_kenzok8
```

此 recipe 与现有 `luci_app_honk` 使用相同的核心包名，不能同时启用。如果设备或 recipe set 已启用旧版，还需加入：

```ini
DISABLE_RECIPES=luci_app_honk
```
